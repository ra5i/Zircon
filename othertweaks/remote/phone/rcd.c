#include <CoreFoundation/CoreFoundation.h>
#include <CoreVideo/CoreVideo.h>
#include <IOSurface/IOSurfaceRef.h>
#include <VideoToolbox/VideoToolbox.h>
#include <arpa/inet.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <dns_sd.h>
#include <errno.h>
#include <fcntl.h>
#include <mach-o/dyld.h>
#include <mach/mach_time.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <notify.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdarg.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#include "air.h"
#include "hid.h"
#include "snd.h"
#include "wire.h"

extern bool CARenderServerRenderDisplay(mach_port_t, CFStringRef, IOSurfaceRef, int32_t, int32_t);

#define POOL 4
#define QMAX 3
#define AMAX 12
#define FARQ (48 * 1024)
#define USBQ (256 * 1024)
#define NAMEMAX 60
#define IDLE 1800
#define GUEST 8
#define KEYDIR "/etc/zircon-rc/clients"

typedef struct {
    uint8_t *data;
    uint32_t len;
    uint8_t kind;
} Item;

typedef struct {
    int fd;
    int port;
    pthread_t thr;
    atomic_bool live;
} Lsn;

static const char *(*jbfn)(const char *);
static char name[NAMEMAX + 1] = "iPhone";

static pthread_mutex_t slock = PTHREAD_MUTEX_INITIALIZER;
static uint32_t epoch;
static uint8_t sk[32], mk[32];
static uint32_t mseq;
static pthread_mutex_t wlock = PTHREAD_MUTEX_INITIALIZER;
static int mfd = -1;
static uint32_t cutep;
static const char *cutby;
static bool wifi;
static atomic_bool want, halt;

static IOSurfaceRef surf[POOL];
static CVPixelBufferRef pix[POOL];
static atomic_int busy[POOL];
static VTCompressionSessionRef vt;
static int vw, vh, sw, sh;
static int full = 30000000;
static atomic_int mode;
static int cur, rate;
static bool hevc;
static uint32_t fno;

static Item que[QMAX * 2];
static int qn;
static Item aq[AMAX];
static int an;
static pthread_mutex_t qlock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t qcond = PTHREAD_COND_INITIALIZER;
static atomic_ullong nsent, ndrop, nbyte, ncap, nfresh, nfull, capus, nskip, nasent, nadrop;
extern atomic_int sndre;

static dispatch_queue_t hq;
static atomic_int guest;
static Lsn *lan[2];
static DNSServiceRef bon;
static int stok;
static atomic_bool hon;
static atomic_uint beat;
static atomic_long since;

static double nowms(void)
{
    static mach_timebase_info_data_t tb;
    if (!tb.denom) mach_timebase_info(&tb);
    return (double)mach_absolute_time() * tb.numer / tb.denom / 1e6;
}

static void say(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void say(const char *fmt, ...)
{
    va_list a;
    va_start(a, fmt);
    fprintf(stderr, "zircon-rcd: ");
    vfprintf(stderr, fmt, a);
    fputc('\n', stderr);
    va_end(a);
}

static const char *jb(const char *p)
{
    static char buf[4][512];
    static int i;
    if (!jbfn) return p;
    i = (i + 1) & 3;
    snprintf(buf[i], sizeof buf[i], "%s", jbfn(p));
    return buf[i];
}

static bool okid(const char *id)
{
    if (strlen(id) != 32) return false;
    for (int i = 0; i < 32; i++)
        if (!((id[i] >= '0' && id[i] <= '9') || (id[i] >= 'a' && id[i] <= 'f'))) return false;
    return true;
}

static bool loadk(const char *id, uint8_t key[32])
{
    if (!okid(id)) return false;
    char p[600];
    snprintf(p, sizeof p, "%s/%s.key", jb(KEYDIR), id);
    int fd = open(p, O_RDONLY | O_NOFOLLOW);
    if (fd < 0) return false;
    bool ok = rdn(fd, key, 32) == 0;
    close(fd);
    return ok;
}

static void pub(void)
{
    uint64_t v = ZR_ST_UP | ((uint64_t)(atomic_load(&beat) & 0xFFFF) << 8);
    if (atomic_load(&hon)) v |= ZR_ST_HOST;
    pthread_mutex_lock(&slock);
    if (epoch) v |= ZR_ST_LIVE;
    if (epoch && wifi) v |= ZR_ST_WIFI;
    pthread_mutex_unlock(&slock);
    notify_set_state(stok, v);
    notify_post(ZR_NOTE_STATE);
}

static void drop(uint32_t e, const char *why)
{
    pthread_mutex_lock(&slock);
    int fd = -1;
    bool hit = e && epoch == e;
    if (hit) {
        fd = mfd;
        mfd = -1;
        epoch = 0;
        wifi = false;
        cutep = e;
        cutby = why;
        memset(sk, 0, sizeof sk);
        memset(mk, 0, sizeof mk);
    }
    pthread_mutex_unlock(&slock);
    if (!hit) return;
    if (fd >= 0) {
        shutdown(fd, SHUT_RDWR);
        pthread_mutex_lock(&wlock);
        close(fd);
        pthread_mutex_unlock(&wlock);
    }
    relall();
    snddn();
    airset(false);
    atomic_store(&mode, 0);
    pub();
}

static void aenq(const void *src, uint32_t len)
{
    uint8_t *p = malloc(len + ZR_TAG);
    memcpy(p, src, len);
    pthread_mutex_lock(&qlock);
    if (an == AMAX) {
        free(aq[0].data);
        atomic_fetch_add(&nadrop, 1);
        memmove(aq, aq + 1, sizeof(Item) * (size_t)--an);
    }
    aq[an++] = (Item){p, len, ZR_AUDIO};
    pthread_cond_signal(&qcond);
    pthread_mutex_unlock(&qlock);
}

static void idle(void)
{
    uint8_t *p = malloc(ZR_TAG);
    pthread_mutex_lock(&qlock);
    if (qn || an) {
        free(p);
    } else {
        aq[an++] = (Item){p, 0, ZR_IDLE};
        pthread_cond_signal(&qcond);
    }
    pthread_mutex_unlock(&qlock);
}

static int backed(bool *far)
{
    int n = 0;
    socklen_t l = sizeof n;
    pthread_mutex_lock(&slock);
    *far = wifi;
    if (mfd >= 0) getsockopt(mfd, SOL_SOCKET, SO_NWRITE, &n, &l);
    pthread_mutex_unlock(&slock);
    pthread_mutex_lock(&qlock);
    int q = qn;
    pthread_mutex_unlock(&qlock);
    return q ? 1 << 30 : n;
}

static void enq(uint8_t kind, uint8_t *data, uint32_t len, bool key)
{
    pthread_mutex_lock(&qlock);
    if (key || qn >= QMAX) {
        for (int i = 0; i < qn; i++) {
            free(que[i].data);
            atomic_fetch_add(&ndrop, 1);
        }
        qn = 0;
        if (!key) {
            atomic_store(&want, true);
            free(data);
            pthread_mutex_unlock(&qlock);
            return;
        }
    }
    que[qn++] = (Item){data, len, kind};
    pthread_cond_signal(&qcond);
    pthread_mutex_unlock(&qlock);
}

static void *pump(void *arg)
{
    for (;;) {
        pthread_mutex_lock(&qlock);
        while (!qn && !an) pthread_cond_wait(&qcond, &qlock);
        Item it;
        if (an) {
            it = aq[0];
            memmove(aq, aq + 1, sizeof(Item) * (size_t)--an);
        } else {
            it = que[0];
            memmove(que, que + 1, sizeof(Item) * (size_t)--qn);
        }
        pthread_mutex_unlock(&qlock);
        pthread_mutex_lock(&wlock);
        pthread_mutex_lock(&slock);
        int fd = mfd;
        uint32_t e = epoch, sq = fd >= 0 ? ++mseq : 0;
        uint8_t k[32], m[32];
        memcpy(k, sk, 32);
        memcpy(m, mk, 32);
        pthread_mutex_unlock(&slock);
        if (fd >= 0) {
            uint8_t hd[ZR_HEADER];
            mkhd(hd, it.kind, e, sq, it.len);
            ctr(m, e, sq, ZR_DIR_MEDIA, it.data, it.len);
            tagof(k, hd, it.data, it.len, it.data + it.len);
            if (putf(fd, it.kind, e, sq, it.data, it.len + ZR_TAG) == 0) {
                atomic_fetch_add(&nsent, 1);
                if (it.kind == ZR_AUDIO) atomic_fetch_add(&nasent, 1);
                atomic_fetch_add(&nbyte, it.len);
            } else {
                shutdown(fd, SHUT_RDWR);
            }
        }
        pthread_mutex_unlock(&wlock);
        free(it.data);
    }
    return arg;
}

static void onenc(void *ref, void *src, OSStatus st, VTEncodeInfoFlags fl, CMSampleBufferRef sb)
{
    int slot = (int)(intptr_t)src;
    atomic_store(&busy[slot], 0);
    if (st != noErr || !sb || (fl & kVTEncodeInfo_FrameDropped)) {
        atomic_store(&want, true);
        return;
    }
    CFArrayRef att = CMSampleBufferGetSampleAttachmentsArray(sb, false);
    bool key = true;
    if (att && CFArrayGetCount(att)) {
        CFDictionaryRef d = CFArrayGetValueAtIndex(att, 0);
        key = !CFDictionaryContainsKey(d, kCMSampleAttachmentKey_NotSync);
    }
    CMFormatDescriptionRef fmt = CMSampleBufferGetFormatDescription(sb);
    if (key && fmt) {
        size_t cnt = 0;
        OSStatus (*ps)(CMFormatDescriptionRef, size_t, const uint8_t **, size_t *, size_t *, int *) =
            hevc ? CMVideoFormatDescriptionGetHEVCParameterSetAtIndex : CMVideoFormatDescriptionGetH264ParameterSetAtIndex;
        ps(fmt, 0, NULL, NULL, &cnt, NULL);
        uint8_t *p = malloc(8192 + ZR_TAG), *w = p + 6;
        pw(p, (uint16_t)vw);
        pw(p + 2, (uint16_t)vh);
        p[4] = hevc;
        p[5] = (uint8_t)cnt;
        for (size_t i = 0; i < cnt; i++) {
            const uint8_t *q;
            size_t n;
            if (ps(fmt, i, &q, &n, NULL, NULL) || w + 2 + n > p + 8192) {
                free(p);
                return;
            }
            pw(w, (uint16_t)n);
            memcpy(w + 2, q, n);
            w += 2 + n;
        }
        enq(ZR_FORMAT, p, (uint32_t)(w - p), true);
    }
    CMBlockBufferRef bb = CMSampleBufferGetDataBuffer(sb);
    size_t n = CMBlockBufferGetDataLength(bb);
    if (n > ZR_MEDIA_MAX - 16 - ZR_TAG) {
        atomic_store(&want, true);
        return;
    }
    uint8_t *p = malloc(16 + n + ZR_TAG);
    CMTime pts = CMSampleBufferGetPresentationTimeStamp(sb);
    p[0] = key;
    p[1] = p[2] = p[3] = 0;
    pd(p + 4, fno++);
    pq(p + 8, (uint64_t)(CMTimeGetSeconds(pts) * 1e6));
    CMBlockBufferCopyDataBytes(bb, 0, n, p + 16);
    enq(ZR_VIDEO, p, (uint32_t)(16 + n), false);
}

static void setn(CFMutableDictionaryRef d, CFStringRef k, int32_t v)
{
    CFNumberRef n = CFNumberCreate(NULL, kCFNumberSInt32Type, &v);
    CFDictionarySetValue(d, k, n);
    CFRelease(n);
}

static int prop(CFStringRef k, CFTypeRef v)
{
    OSStatus s = VTSessionSetProperty(vt, k, v);
    if (s) {
        char b[128] = "";
        CFStringGetCString(k, b, sizeof b, kCFStringEncodingUTF8);
        say("encoder refused %s: %d", b, (int)s);
    }
    return s;
}

static void propn(CFStringRef k, int32_t v)
{
    CFNumberRef n = CFNumberCreate(NULL, kCFNumberSInt32Type, &v);
    prop(k, n);
    CFRelease(n);
}

static bool surfup(int w, int h)
{
    sw = w;
    sh = h;
    for (int i = 0; i < POOL; i++) {
        CFMutableDictionaryRef p = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        setn(p, kIOSurfaceWidth, w);
        setn(p, kIOSurfaceHeight, h);
        setn(p, kIOSurfaceBytesPerElement, 4);
        setn(p, kIOSurfacePixelFormat, 'BGRA');
        surf[i] = IOSurfaceCreate(p);
        CFRelease(p);
        if (!surf[i]) {
            say("IOSurfaceCreate failed");
            return false;
        }
        CVReturn cr = CVPixelBufferCreateWithIOSurface(NULL, surf[i], NULL, &pix[i]);
        if (cr) {
            say("CVPixelBufferCreateWithIOSurface %d", cr);
            return false;
        }
    }
    return true;
}

#define FHD 1
#define AVC 2

static int top(int m) { return m & FHD ? full * 3 / 5 : full; }

static bool encup(int m)
{
    if (vt) {
        VTCompressionSessionCompleteFrames(vt, kCMTimeInvalid);
        VTCompressionSessionInvalidate(vt);
        CFRelease(vt);
        vt = NULL;
    }
    int w = sw, h = sh;
    if (m & FHD && w > 1080) {
        h = (int)((int64_t)sh * 1080 / sw) & ~1;
        w = 1080;
    }
    hevc = !(m & AVC);
    if (!hevc && h > 2304) {
        w = (int)((int64_t)w * 2304 / h) & ~1;
        h = 2304;
    }
    vw = w;
    vh = h;
    cur = m;
    rate = top(m);
    CFMutableDictionaryRef spec = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    if (!hevc) CFDictionarySetValue(spec, kVTVideoEncoderSpecification_EnableLowLatencyRateControl, kCFBooleanTrue);
    OSStatus s = VTCompressionSessionCreate(NULL, w, h, hevc ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264, spec, NULL, NULL, onenc, NULL, &vt);
    CFRelease(spec);
    if (s) {
        say("VTCompressionSessionCreate %d", (int)s);
        return false;
    }
    CFBooleanRef hw = NULL;
    VTSessionCopyProperty(vt, CFSTR("UsingHardwareAcceleratedVideoEncoder"), NULL, &hw);
    say("encoder %s %dx%d hardware=%s", hevc ? "hevc" : "h264", w, h, hw == kCFBooleanTrue ? "yes" : hw ? "no" : "unknown");
    if (hw) CFRelease(hw);
    prop(kVTCompressionPropertyKey_RealTime, kCFBooleanTrue);
    prop(kVTCompressionPropertyKey_ProfileLevel, hevc ? kVTProfileLevel_HEVC_Main_AutoLevel : kVTProfileLevel_H264_High_AutoLevel);
    prop(kVTCompressionPropertyKey_AllowFrameReordering, kCFBooleanFalse);
    propn(kVTCompressionPropertyKey_ExpectedFrameRate, 60);
    propn(kVTCompressionPropertyKey_MaxKeyFrameInterval, 600);
    propn(kVTCompressionPropertyKey_AverageBitRate, rate);
    VTCompressionSessionPrepareToEncodeFrames(vt);
    return true;
}

static uint64_t grid(IOSurfaceRef s)
{
    IOSurfaceLock(s, kIOSurfaceLockReadOnly, NULL);
    const uint8_t *b = IOSurfaceGetBaseAddress(s);
    size_t stride = IOSurfaceGetBytesPerRow(s);
    uint64_t x = 1469598103934665603ULL;
    for (int y = 3; y < sh; y += 20)
        for (int c = 3; c < sw; c += 20) {
            x ^= *(const uint32_t *)(b + (size_t)y * stride + (size_t)c * 4);
            x *= 1099511628211ULL;
        }
    IOSurfaceUnlock(s, kIOSurfaceLockReadOnly, NULL);
    return x;
}

static void *grab(void *arg)
{
    CFStringRef lcd = CFSTR("LCD");
    uint64_t last = 0;
    double sent = 0, mark = nowms(), held = 0, ping = 0;
    int slot = 0;
    for (;;) {
        pthread_mutex_lock(&slock);
        bool live = epoch && mfd >= 0;
        pthread_mutex_unlock(&slock);
        if (!live) {
            usleep(50000);
            last = 0;
            mark = nowms();
            held = 0;
            continue;
        }
        double beg = nowms();
        int m = atomic_load(&mode);
        if (m != cur) {
            if (!encup(m)) exit(1);
            atomic_store(&want, true);
        }
        if (beg - mark > 1000) {
            int up = top(cur), now = rate;
            if (held > 250) now = now * 3 / 4 < 4000000 ? 4000000 : now * 3 / 4;
            else if (held < 60 && now < up) now = now * 11 / 10 > up ? up : now * 11 / 10;
            if (now != rate) {
                rate = now;
                propn(kVTCompressionPropertyKey_AverageBitRate, rate);
            }
            mark = beg;
            held = 0;
        }
        bool far;
        int left = backed(&far);
        if (left > (far ? FARQ : USBQ)) {
            atomic_fetch_add(&nskip, 1);
            usleep(2000);
            held += nowms() - beg;
            continue;
        }
        if (far && beg - ping > 25) {
            ping = beg;
            idle();
        }
        int s = -1;
        for (int i = 0; i < POOL; i++) {
            int k = (slot + i) % POOL;
            if (!atomic_load(&busy[k])) {
                s = k;
                break;
            }
        }
        if (s < 0) {
            atomic_fetch_add(&nfull, 1);
            usleep(1000);
            continue;
        }
        CARenderServerRenderDisplay(0, lcd, surf[s], 0, 0);
        atomic_fetch_add(&capus, (unsigned long long)((nowms() - beg) * 1000));
        atomic_fetch_add(&ncap, 1);
        uint64_t hs = grid(surf[s]);
        bool force = atomic_exchange(&want, false);
        if (hs != last || force || beg - sent > 1000) {
            last = hs;
            sent = beg;
            atomic_fetch_add(&nfresh, 1);
            atomic_store(&busy[s], 1);
            slot = (s + 1) % POOL;
            CFDictionaryRef props = NULL;
            if (force) {
                const void *k = kVTEncodeFrameOptionKey_ForceKeyFrame, *v = kCFBooleanTrue;
                props = CFDictionaryCreate(NULL, &k, &v, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
            }
            OSStatus st = VTCompressionSessionEncodeFrame(vt, pix[s], CMTimeMake((int64_t)(beg * 1000), 1000000), kCMTimeInvalid,
                                                          props, (void *)(intptr_t)s, NULL);
            if (props) CFRelease(props);
            if (st) {
                atomic_store(&busy[s], 0);
                atomic_store(&want, true);
            }
        }
        double spent = nowms() - beg;
        if (spent < 7.5) usleep((useconds_t)((7.5 - spent) * 1000));
    }
    return arg;
}

static void stats(char *out, size_t n)
{
    snprintf(out, n, "{\"pool_full\":%llu,\"cap_us\":%llu,\"re\":%d,\"rev\":4,\"asent\":%llu,\"adrop\":%llu,\"skip\":%llu,\"rate\":%d,\"captures\":%llu,\"fresh\":%llu,\"sent\":%llu,\"dropped\":%llu,\"bytes\":%llu,\"width\":%d,\"height\":%d}",
             atomic_load(&nfull), atomic_load(&capus), atomic_load(&sndre), atomic_load(&nasent), atomic_load(&nadrop), atomic_load(&nskip), rate, atomic_load(&ncap), atomic_load(&nfresh), atomic_load(&nsent),
             atomic_load(&ndrop), atomic_load(&nbyte), vw, vh);
}

static uint8_t newpc(const uint8_t *p)
{
    static atomic_bool busy;
    CFTypeRef (*mk)(CFAllocatorRef, CFTimeInterval, CFOptionFlags, SInt32 *, CFDictionaryRef) = dlsym(RTLD_DEFAULT, "CFUserNotificationCreate");
    SInt32 (*hear)(CFTypeRef, CFTimeInterval, CFOptionFlags *) = dlsym(RTLD_DEFAULT, "CFUserNotificationReceiveResponse");
    SInt32 (*hide)(CFTypeRef) = dlsym(RTLD_DEFAULT, "CFUserNotificationCancel");
    char id[33];
    uint8_t h[32], got[32];
    memcpy(id, p, 32);
    id[32] = 0;
    if (!okid(id) || !mk || !hear || !hide) return 3;
    if (atomic_exchange(&busy, true)) return 2;
    const void *q[] = {"zrc-pair", id};
    size_t l[] = {8, 32};
    hm(p + 32, q, l, 2, h);
    uint8_t st = 3;
    CFStringRef msg = CFStringCreateWithFormat(NULL, NULL, CFSTR("It will be able to see and control this iPhone. Allow only if the computer shows the code %06u."), gd(h) % 1000000);
    const void *k[] = {CFSTR("AlertHeader"), CFSTR("AlertMessage"), CFSTR("DefaultButtonTitle"), CFSTR("AlternateButtonTitle"), CFSTR("AlertTopMost")};
    const void *v[] = {CFSTR("Pair a computer with Zircon RC?"), msg, CFSTR("Don't Allow"), CFSTR("Allow"), kCFBooleanTrue};
    CFDictionaryRef d = CFDictionaryCreate(NULL, k, v, 5, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    SInt32 err = 0;
    CFTypeRef n = mk(NULL, 45, 1, &err, d);
    if (n && !err) {
        CFOptionFlags r = 0;
        if (hear(n, 45, &r)) {
            hide(n);
            st = 4;
        } else {
            st = (r & 3) == 1 ? 0 : (r & 3) == 3 ? 4 : 1;
        }
    } else {
        say("pairing alert: %d", (int)err);
    }
    if (n) CFRelease(n);
    CFRelease(d);
    CFRelease(msg);
    if (!st) {
        char o[129];
        for (int i = 0; i < 32; i++) snprintf(o + i * 4, 5, "\\%03o", p[32 + i]);
        printf("%s %s\n", id, o);
        fflush(stdout);
        memset(o, 0, sizeof o);
        st = 3;
        for (int i = 0; i < 40 && st; i++) {
            usleep(100000);
            if (loadk(id, got) && !timingsafe_bcmp(got, p + 32, 32)) st = 0;
        }
        memset(got, 0, sizeof got);
    }
    say("pairing a computer: %d", st);
    usleep(1000000);
    atomic_store(&busy, false);
    return st;
}

static bool login(int fd, bool far, uint8_t skey[32], uint8_t mkey[32], uint32_t *ep)
{
    uint8_t hd[ZR_HEADER], buf[ZR_CONTROL_MAX], nc[32], np[32], key[32];
    uint32_t len;
    int k = getf(fd, hd, buf, sizeof buf, &len);
    if (k == ZR_PAIR && len == 64 && !far) {
        uint8_t st = newpc(buf);
        memset(buf, 0, 64);
        putf(fd, ZR_PAIRED, 0, 0, &st, 1);
        return false;
    }
    if (k != ZR_HELLO || len != 64) return false;
    char cid[33];
    memcpy(cid, buf, 32);
    cid[32] = 0;
    memcpy(nc, buf + 32, 32);
    arc4random_buf(np, 32);
    bool known = loadk(cid, key);
    uint8_t ack[33 + NAMEMAX];
    size_t nl = strlen(name);
    ack[0] = known ? 0 : 1;
    memcpy(ack + 1, np, 32);
    memcpy(ack + 33, name, nl);
    if (putf(fd, ZR_HELLO_ACK, 0, 0, ack, (uint32_t)(33 + nl)) || !known) return false;
    if (getf(fd, hd, buf, sizeof buf, &len) != ZR_AUTH || len != 32) return false;
    const void *pa[] = {"zrc-auth-mac", nc, np, cid};
    size_t la[] = {12, 32, 32, 32};
    uint8_t exp[32], proof[32];
    hm(key, pa, la, 4, exp);
    if (timingsafe_bcmp(exp, buf, 32)) {
        putf(fd, ZR_ERROR, 0, 0, "auth", 4);
        say("rejected a client with a wrong key");
        return false;
    }
    const void *pb[] = {"zrc-auth-phone", nc, np};
    size_t lb[] = {14, 32, 32};
    hm(key, pb, lb, 3, proof);
    const void *pc[] = {"zrc-session", nc, np};
    size_t lc[] = {11, 32, 32};
    hm(key, pc, lc, 3, skey);
    memset(key, 0, sizeof key);
    hlab(skey, "zrc-enc-med", mkey);
    pthread_mutex_lock(&slock);
    uint32_t old = epoch;
    pthread_mutex_unlock(&slock);
    drop(old, "taken");
    if (far && !atomic_load(&hon)) return false;
    static uint32_t count;
    pthread_mutex_lock(&slock);
    *ep = epoch = ++count;
    wifi = far;
    mseq = 0;
    memcpy(sk, skey, 32);
    memcpy(mk, mkey, 32);
    pthread_mutex_unlock(&slock);
    atomic_fetch_and(&mode, ~AVC);
    atomic_store(&halt, false);
    if (far) airset(true);
    hidrst();
    uint8_t ok[36];
    memcpy(ok, proof, 32);
    pd(ok + 32, *ep);
    if (putf(fd, ZR_AUTH_OK, *ep, 0, ok, sizeof ok)) return false;
    say("session %u started%s", *ep, far ? " over wi-fi" : "");
    pub();
    return true;
}

static bool isfar(int fd)
{
    struct sockaddr_in a;
    socklen_t n = sizeof a;
    if (getpeername(fd, (struct sockaddr *)&a, &n) || a.sin_family != AF_INET) return true;
    return (ntohl(a.sin_addr.s_addr) >> 24) != 127;
}

typedef struct { uint8_t *q; uint32_t n; } Ask;

static pthread_mutex_t ailock = PTHREAD_MUTEX_INITIALIZER;

static void *aiask(void *arg)
{
    Ask *a = arg;
    uint32_t n = 0;
    uint8_t *r = NULL;
    int oe = 0, saw = 0;
    char ex[1024], rq[1200], rs[1200];
    uint32_t xl = sizeof ex;
    ex[0] = 0;
    _NSGetExecutablePath(ex, &xl);
    char *cut = strstr(ex, "/usr/bin/");
    if (cut && strstr(ex, ".jbroot-")) *cut = 0;
    else ex[0] = 0;
    snprintf(rq, sizeof rq, "%s/var/mobile/Library/Preferences/com.ra5i.zai.req", ex);
    snprintf(rs, sizeof rs, "%s/var/mobile/Library/Preferences/com.ra5i.zai.res", ex);
    unlink(rs);
    int f = open(rq, O_WRONLY | O_CREAT | O_TRUNC, 0666);
    if (f < 0) oe = errno;
    if (f >= 0) {
        fchmod(f, 0666);
        (void)!write(f, a->q, a->n);
        close(f);
        for (int i = 0; i < 400 && !r; i++) {
            usleep(20000);
            int g = open(rs, O_RDONLY);
            if (g < 0) continue;
            saw = 1;
            struct stat st;
            if (fstat(g, &st) == 0 && st.st_size > 0 && st.st_size < (4 << 20)) {
                r = malloc((size_t)st.st_size + ZR_TAG);
                ssize_t k = read(g, r, (size_t)st.st_size);
                if (k > 0) n = (uint32_t)k;
                else {
                    free(r);
                    r = NULL;
                }
            }
            close(g);
        }
        unlink(rs);
    }
    pthread_mutex_unlock(&ailock);
    if (!r) {
        r = malloc(300);
        n = (uint32_t)snprintf((char *)r, 260, "{\"err\":\"Zircon AI is not running on the iPhone (open %d, saw %d)\"}", oe, saw);
    }
    pthread_mutex_lock(&qlock);
    if (an == AMAX) {
        free(aq[0].data);
        atomic_fetch_add(&nadrop, 1);
        memmove(aq, aq + 1, sizeof(Item) * (size_t)--an);
    }
    aq[an++] = (Item){r, n, ZR_AIR};
    pthread_cond_signal(&qcond);
    pthread_mutex_unlock(&qlock);
    free(a->q);
    free(a);
    return NULL;
}

static void *ctl(void *arg)
{
    int fd = (int)(intptr_t)arg;
    uint8_t hd[ZR_HEADER], buf[ZR_CONTROL_MAX], skey[32], mkey[32], ckey[32];
    uint32_t len, ep = 0, last = 0;
    struct timeval tv = {5, 0};
    bool far = isfar(fd);
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof tv);
    if (far && atomic_fetch_add(&guest, 1) >= GUEST) goto out;
    if (!login(fd, far, skey, mkey, &ep)) {
        drop(ep, "gone");
        goto out;
    }
    hlab(skey, "zrc-enc-ctl", ckey);
    for (;;) {
        int k = getf(fd, hd, buf, sizeof buf, &len);
        if (k < 0) break;
        pthread_mutex_lock(&slock);
        bool cur = epoch == ep;
        const char *why = !cur && cutep == ep ? cutby : NULL;
        pthread_mutex_unlock(&slock);
        if (!cur) {
            if (why) putf(fd, ZR_ERROR, ep, 0, why, (uint32_t)strlen(why));
            break;
        }
        uint32_t seq = gd(hd + 8);
        if (gd(hd + 4) != ep || seq <= last || !tagok(skey, hd, buf, len)) {
            say("session %u: rejected a message (kind %d, seq %u)", ep, k, seq);
            break;
        }
        last = seq;
        uint32_t body = len - ZR_TAG;
        ctr(ckey, ep, seq, ZR_DIR_CONTROL, buf, body);
        if (k == ZR_TOUCH) {
            for (uint32_t o = 0; o + 10 <= body; o += 10)
                touch(buf[o], buf[o + 1], gw(buf + o + 2) / 65535.0, gw(buf + o + 4) / 65535.0, gd(buf + o + 6));
        } else if (k == ZR_KEY) {
            if (body == 5) keyev(gw(buf), gw(buf + 2), buf[4]);
        } else if (k == ZR_RELEASE_ALL) {
            relall();
        } else if (k == ZR_KEYFRAME) {
            atomic_store(&want, true);
        } else if (k == ZR_MODE) {
            if (body == 2 || body == 3) {
                atomic_store(&mode, (buf[0] ? FHD : 0) | (body == 3 && buf[2] ? AVC : 0));
                if (buf[1]) sndup(aenq);
                else snddn();
            }
        } else if (k == ZR_AI) {
            if (body > 0 && body <= 4096) {
                Ask *a = malloc(sizeof *a);
                a->q = malloc(body);
                memcpy(a->q, buf, body);
                a->n = body;
                pthread_t t;
                if (pthread_create(&t, NULL, aiask, a)) {
                    free(a->q);
                    free(a);
                } else {
                    pthread_detach(t);
                }
            }
        } else if (k == ZR_PING) {
            uint8_t pong[16 + 2048];
            char js[2048];
            memcpy(pong, buf, body < 8 ? body : 8);
            pq(pong + 8, (uint64_t)(nowms() * 1000));
            stats(js, sizeof js);
            size_t jl = strlen(js);
            memcpy(pong + 16, js, jl);
            if (putf(fd, ZR_PONG, ep, 0, pong, (uint32_t)(16 + jl))) break;
        } else {
            break;
        }
    }
    if (ep) {
        drop(ep, "gone");
        say("session %u ended", ep);
    }
out:
    if (far) atomic_fetch_sub(&guest, 1);
    memset(skey, 0, sizeof skey);
    memset(mkey, 0, sizeof mkey);
    memset(ckey, 0, sizeof ckey);
    close(fd);
    return NULL;
}

static void *med(void *arg)
{
    int fd = (int)(intptr_t)arg;
    uint8_t hd[ZR_HEADER], buf[64];
    uint32_t len;
    struct timeval tv = {5, 0};
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
    if (getf(fd, hd, buf, sizeof buf, &len) != ZR_MEDIA_OPEN || len != 36) {
        close(fd);
        return NULL;
    }
    uint32_t e = gd(buf);
    pthread_mutex_lock(&slock);
    bool ok = false;
    if (epoch && e == epoch) {
        uint8_t eb[4], tag[32];
        pd(eb, e);
        const void *p[] = {"zrc-media", eb};
        size_t l[] = {9, 4};
        hm(sk, p, l, 2, tag);
        ok = timingsafe_bcmp(tag, buf + 4, 32) == 0;
    }
    int prev = -1;
    if (ok) {
        prev = mfd;
        mfd = fd;
        int one = 1, bufsz = 1 << 20;
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
        setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &bufsz, sizeof bufsz);
        tv.tv_sec = 2;
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof tv);
        atomic_store(&want, true);
    }
    pthread_mutex_unlock(&slock);
    if (prev >= 0) {
        shutdown(prev, SHUT_RDWR);
        pthread_mutex_lock(&wlock);
        close(prev);
        pthread_mutex_unlock(&wlock);
    }
    if (!ok) {
        putf(fd, ZR_ERROR, 0, 0, "auth", 4);
        close(fd);
    }
    return NULL;
}

static int bindto(int port, uint32_t addr)
{
    int s = socket(AF_INET, SOCK_STREAM, 0), one = 1;
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    struct sockaddr_in a = {.sin_family = AF_INET, .sin_port = htons(port), .sin_addr.s_addr = htonl(addr)};
    if (bind(s, (struct sockaddr *)&a, sizeof a) || listen(s, 4)) {
        say("listen %d: %s", port, strerror(errno));
        close(s);
        return -1;
    }
    return s;
}

static void *accs(void *arg)
{
    Lsn *l = arg;
    while (atomic_load(&l->live)) {
        struct pollfd p = {l->fd, POLLIN, 0};
        if (poll(&p, 1, 100) <= 0) continue;
        int c = accept(l->fd, NULL, NULL);
        if (c < 0) continue;
        int one = 1;
        setsockopt(c, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
        setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
        pthread_t t;
        if (pthread_create(&t, NULL, l->port == ZR_PORT_CONTROL ? ctl : med, (void *)(intptr_t)c)) close(c);
        else pthread_detach(t);
    }
    return NULL;
}

static Lsn *lopen(int port, uint32_t addr)
{
    int fd = bindto(port, addr);
    if (fd < 0) return NULL;
    Lsn *l = calloc(1, sizeof *l);
    l->fd = fd;
    l->port = port;
    atomic_store(&l->live, true);
    pthread_create(&l->thr, NULL, accs, l);
    return l;
}

static void lshut(void)
{
    for (int i = 0; i < 2; i++) {
        if (!lan[i]) continue;
        atomic_store(&lan[i]->live, false);
        pthread_join(lan[i]->thr, NULL);
        close(lan[i]->fd);
        free(lan[i]);
        lan[i] = NULL;
    }
}

static void onbon(DNSServiceRef ref, DNSServiceFlags fl, DNSServiceErrorType e, const char *n, const char *k, const char *d, void *arg)
{
    if (e) say("bonjour: %d", (int)e);
}

static void host(bool on)
{
    if (on && !atomic_load(&hon)) {
        lan[0] = lopen(ZR_PORT_CONTROL, INADDR_ANY);
        lan[1] = lopen(ZR_PORT_MEDIA, INADDR_ANY);
        if (!lan[0] || !lan[1]) {
            lshut();
        } else {
            DNSServiceErrorType e = DNSServiceRegister(&bon, 0, 0, name, ZR_SERVICE, NULL, NULL, htons(ZR_PORT_CONTROL), 0, NULL, onbon, NULL);
            if (e) {
                say("bonjour: %d", (int)e);
                bon = NULL;
            } else {
                DNSServiceSetDispatchQueue(bon, hq);
            }
            atomic_store(&since, (long)time(NULL));
            atomic_store(&hon, true);
            say("hosting on the network");
        }
    } else if (!on && atomic_load(&hon)) {
        atomic_store(&hon, false);
        lshut();
        if (bon) DNSServiceRefDeallocate(bon);
        bon = NULL;
        pthread_mutex_lock(&slock);
        uint32_t e = wifi ? epoch : 0;
        pthread_mutex_unlock(&slock);
        drop(e, "off");
        say("stopped hosting");
    }
    pub();
}

static void onhup(int sig) { atomic_store(&halt, true); }

static void *watch(void *arg)
{
    int tick = 0;
    for (;;) {
        if (tick % 10 == 9) sndchk();
        if (++tick % 40 == 0) {
            atomic_fetch_add(&beat, 1);
            pub();
            airchk();
        }
        if (atomic_load(&halt)) {
            relall();
            pthread_mutex_lock(&slock);
            uint32_t e = epoch;
            pthread_mutex_unlock(&slock);
            if (e) {
                drop(e, "stop");
                say("control stopped on the phone");
            }
            atomic_store(&halt, false);
        }
        if (atomic_load(&hon)) {
            pthread_mutex_lock(&slock);
            bool live = epoch != 0;
            pthread_mutex_unlock(&slock);
            long now = (long)time(NULL);
            if (live) atomic_store(&since, now);
            else if (now - atomic_load(&since) > IDLE) {
                say("no one connected for a while");
                atomic_store(&since, now);
                dispatch_async(hq, ^{ host(false); });
            }
        }
        usleep(50000);
    }
    return arg;
}

static const char *plainroot(const char *p) { return p; }

static const char *rootless(const char *p)
{
    static char buf[512];
    snprintf(buf, sizeof buf, "/var/jb%s", p);
    return buf;
}

static void rooth(void)
{
    void *rh = dlopen("@executable_path/../../lib/libroothide.dylib", RTLD_NOW);
    jbfn = dlsym(rh ? rh : RTLD_DEFAULT, "jbroot");
    if (jbfn) return;
    char ex[1024];
    uint32_t n = sizeof ex;
    if (_NSGetExecutablePath(ex, &n) || strstr(ex, ".jbroot-")) return;
    if (!strncmp(ex, "/usr/bin/", 9)) jbfn = plainroot;
    else if (strstr(ex, "/var/jb/") || strstr(ex, "/preboot/")) jbfn = rootless;
}

static void gname(void)
{
    void *h = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_NOW);
    CFStringRef (*ask)(CFStringRef) = h ? dlsym(h, "MGCopyAnswer") : NULL;
    CFStringRef s = ask ? ask(CFSTR("UserAssignedDeviceName")) : NULL;
    if (s) {
        char b[NAMEMAX + 1];
        if (CFStringGetCString(s, b, sizeof b, kCFStringEncodingUTF8) && b[0]) {
            size_t n = strlen(b) < NAMEMAX ? strlen(b) : NAMEMAX;
            while (n && n < strlen(b) && (b[n] & 0xC0) == 0x80) n--;
            memcpy(name, b, n);
            name[n] = 0;
        }
        CFRelease(s);
    }
}

static void dims(int *w, int *h)
{
    *w = 1284;
    *h = 2778;
    void *lib = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_NOW);
    CFTypeRef (*ask)(CFStringRef) = lib ? dlsym(lib, "MGCopyAnswer") : NULL;
    if (!ask) return;
    CFTypeRef a = ask(CFSTR("main-screen-width")), b = ask(CFSTR("main-screen-height"));
    int x = 0, y = 0;
    if (a && CFGetTypeID(a) == CFNumberGetTypeID()) CFNumberGetValue(a, kCFNumberIntType, &x);
    if (b && CFGetTypeID(b) == CFNumberGetTypeID()) CFNumberGetValue(b, kCFNumberIntType, &y);
    if (a) CFRelease(a);
    if (b) CFRelease(b);
    if (x < 320 || y < 480) return;
    *w = (x < y ? x : y) & ~1;
    *h = (x < y ? y : x) & ~1;
}

static int hcmd(const char *arg)
{
    int ct, st;
    notify_register_check(ZR_NOTE_CMD, &ct);
    notify_register_check(ZR_NOTE_STATE, &st);
    uint64_t v = 0;
    if (!strcmp(arg, "on") || !strcmp(arg, "off")) {
        notify_set_state(ct, !strcmp(arg, "on") ? ZR_CMD_ON : ZR_CMD_OFF);
        notify_post(ZR_NOTE_CMD);
        usleep(600000);
    } else if (strcmp(arg, "status")) {
        fprintf(stderr, "usage: zircon-rcd host on|off|status\n");
        return 2;
    }
    notify_get_state(st, &v);
    printf("%s\n", (v & ZR_ST_HOST) ? "hosting" : "off");
    return 0;
}

int main(int argc, char **argv)
{
    if (argc == 3 && !strcmp(argv[1], "host")) return hcmd(argv[2]);
    if (argc != 1) {
        fprintf(stderr, "usage: zircon-rcd (started by launchd; see zircon-rcctl)\n");
        return 2;
    }
    signal(SIGPIPE, SIG_IGN);
    airup();
    if (!hidup()) {
        say("HID event system unavailable");
        return 1;
    }
    if (getenv("ZRC_BITRATE")) full = atoi(getenv("ZRC_BITRATE"));
    int w, h;
    dims(&w, &h);
    if (getenv("ZRC_H264")) atomic_store(&mode, AVC);
    if (!surfup(w, h) || !encup(atomic_load(&mode))) return 1;
    rooth();
    if (!jbfn) {
        say("libroothide not found");
        return 1;
    }
    gname();
    notify_register_check(ZR_NOTE_STATE, &stok);
    int ct;
    hq = dispatch_queue_create("zrc.host", NULL);
    notify_register_dispatch(ZR_NOTE_CMD, &ct, hq, ^(int tok) {
        uint64_t v = 0;
        notify_get_state(tok, &v);
        if (v == ZR_CMD_ON) host(true);
        else if (v == ZR_CMD_OFF) host(false);
        else pub();
    });
    pub();
    pthread_t t;
    pthread_create(&t, NULL, pump, NULL);
    pthread_create(&t, NULL, grab, NULL);
    signal(SIGUSR1, onhup);
    pthread_create(&t, NULL, watch, NULL);
    if (!lopen(ZR_PORT_MEDIA, INADDR_LOOPBACK) || !lopen(ZR_PORT_CONTROL, INADDR_LOOPBACK)) return 1;
    for (;;) pause();
}
