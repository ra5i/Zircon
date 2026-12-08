// zircon-rcd: Zircon RC phone service. Streams the screen as hardware H.264 and applies touch and
// key input, only for a paired Mac, over USB (it listens on 127.0.0.1, which usbmuxd reaches).
//
//   zircon-rcd                     run the service (launchd starts it)
// Pairings are stored by zircon-rcctl (a shell tool): this process has no write access to the jbroot.
#include <CommonCrypto/CommonHMAC.h>
#include <CoreFoundation/CoreFoundation.h>
#include <CoreVideo/CoreVideo.h>
#include <IOSurface/IOSurfaceRef.h>
#include <VideoToolbox/VideoToolbox.h>
#include <arpa/inet.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <sys/uio.h>
#include <unistd.h>

#include "rcproto.h"

extern bool CARenderServerRenderDisplay(mach_port_t, CFStringRef, IOSurfaceRef, int32_t, int32_t);

// ---------------------------------------------------------------- utilities

static double now_ms(void) {
    static mach_timebase_info_data_t tb;
    if (!tb.denom) mach_timebase_info(&tb);
    return (double)mach_absolute_time() * tb.numer / tb.denom / 1e6;
}

static void logm(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void logm(const char *fmt, ...) {
    va_list a;
    va_start(a, fmt);
    fprintf(stderr, "zircon-rcd: ");
    vfprintf(stderr, fmt, a);
    fputc('\n', stderr);
    va_end(a);
}

static const char *(*jbroot_fn)(const char *);
static const char *jb(const char *p) {
    static char buf[4][512];
    static int i;
    if (!jbroot_fn) return p;
    i = (i + 1) & 3;
    snprintf(buf[i], sizeof buf[i], "%s", jbroot_fn(p));
    return buf[i];
}

__attribute__((unused)) static int write_all(int fd, const void *p, size_t n) {
    const uint8_t *b = p;
    while (n) {
        ssize_t w = write(fd, b, n);
        if (w < 0 && errno == EINTR) continue;
        if (w <= 0) return -1;
        b += w; n -= (size_t)w;
    }
    return 0;
}

static int read_all(int fd, void *p, size_t n) {
    uint8_t *b = p;
    while (n) {
        ssize_t r = read(fd, b, n);
        if (r < 0 && errno == EINTR) continue;
        if (r <= 0) return -1;
        b += r; n -= (size_t)r;
    }
    return 0;
}

static void put16(uint8_t *p, uint16_t v) { p[0] = v >> 8; p[1] = (uint8_t)v; }
static void put32(uint8_t *p, uint32_t v) { p[0] = v >> 24; p[1] = v >> 16; p[2] = v >> 8; p[3] = (uint8_t)v; }
static void put64(uint8_t *p, uint64_t v) { put32(p, v >> 32); put32(p + 4, (uint32_t)v); }
static uint16_t get16(const uint8_t *p) { return (uint16_t)(p[0] << 8 | p[1]); }
static uint32_t get32(const uint8_t *p) { return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3]; }

static void hmac(const uint8_t *key, size_t klen, const void *parts[], const size_t lens[], int n, uint8_t out[32]) {
    CCHmacContext c;
    CCHmacInit(&c, kCCHmacAlgSHA256, key, klen);
    for (int i = 0; i < n; i++) CCHmacUpdate(&c, parts[i], lens[i]);
    CCHmacFinal(&c, out);
}

// ---------------------------------------------------------------- framing

static int send_frame(int fd, uint8_t kind, uint32_t epoch, uint32_t seq, const void *payload, uint32_t len) {
    uint8_t h[ZR_HEADER];
    h[0] = 'Z'; h[1] = 'R'; h[2] = ZR_VERSION; h[3] = kind;
    put32(h + 4, epoch); put32(h + 8, seq); put32(h + 12, len);
    struct iovec v[2] = {{h, ZR_HEADER}, {(void *)payload, len}};
    size_t total = ZR_HEADER + len;
    while (total) {
        ssize_t w = writev(fd, v, len ? 2 : 1);
        if (w < 0 && errno == EINTR) continue;
        if (w <= 0) return -1;
        total -= (size_t)w;
        for (int i = 0; i < 2 && w; i++) {
            size_t take = (size_t)w < v[i].iov_len ? (size_t)w : v[i].iov_len;
            v[i].iov_base = (uint8_t *)v[i].iov_base + take; v[i].iov_len -= take; w -= (ssize_t)take;
        }
    }
    return 0;
}

// Reads one frame into buf (cap bytes). Returns kind, or -1 on error / malformed input.
static int recv_frame(int fd, uint8_t hdr[ZR_HEADER], uint8_t *buf, uint32_t cap, uint32_t *len) {
    if (read_all(fd, hdr, ZR_HEADER)) return -1;
    if (hdr[0] != 'Z' || hdr[1] != 'R' || hdr[2] != ZR_VERSION) return -1;
    *len = get32(hdr + 12);
    if (*len > cap) return -1;
    if (*len && read_all(fd, buf, *len)) return -1;
    return hdr[3];
}

// ---------------------------------------------------------------- pairing store

#define KEYDIR "/etc/zircon-rc/clients"

static bool valid_client_id(const char *id) {
    size_t n = strlen(id);
    if (n != 32) return false;
    for (size_t i = 0; i < n; i++)
        if (!((id[i] >= '0' && id[i] <= '9') || (id[i] >= 'a' && id[i] <= 'f'))) return false;
    return true;
}

static bool load_key(const char *id, uint8_t key[32]) {
    if (!valid_client_id(id)) return false;
    char p[600];
    snprintf(p, sizeof p, "%s/%s.key", jb(KEYDIR), id);
    int fd = open(p, O_RDONLY | O_NOFOLLOW);
    if (fd < 0) return false;
    bool ok = read_all(fd, key, 32) == 0;
    close(fd);
    return ok;
}

// ---------------------------------------------------------------- input

typedef struct __IOHIDEvent *IOHIDEventRef;
typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;
static IOHIDEventSystemClientRef (*HIDClientCreate)(CFAllocatorRef);
static IOHIDEventRef (*HIDDigitizer)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t,
                                     double, double, double, double, double, Boolean, Boolean, uint32_t);
static IOHIDEventRef (*HIDFinger)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t,
                                  double, double, double, double, double, Boolean, Boolean, uint32_t);
static IOHIDEventRef (*HIDKeyboard)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, Boolean, uint32_t);
static void (*HIDAppend)(IOHIDEventRef, IOHIDEventRef, uint32_t);
static void (*HIDSetInt)(IOHIDEventRef, uint32_t, int);
static void (*HIDSetFloat)(IOHIDEventRef, uint32_t, double);
static void (*HIDSetSender)(IOHIDEventRef, uint64_t);
static void (*HIDDispatch)(IOHIDEventSystemClientRef, IOHIDEventRef);
static IOHIDEventSystemClientRef hid;

// The HID system accepts synthetic touches from this sender ID on iOS 14.8 and later.
#define SENDER 0x8000000817319372ULL
enum { M_TOUCH = 1 << 1, M_POSITION = 1 << 2, M_IDENTITY = 1 << 5, M_ATTRIBUTE = 1 << 6 };

#define MAX_FINGERS 5
static struct { bool down; double x, y; } fingers[MAX_FINGERS];
static uint32_t keys_down[16][2];
static int nkeys;
static pthread_mutex_t input_lock = PTHREAD_MUTEX_INITIALIZER;

// Touches carry the Mac's own event time (µs, wrapping u32). iOS derives flick velocity from event
// timestamps, so they are replayed with the Mac's spacing: local = mac + offset, where offset is the
// smallest local-minus-mac seen (the least-delayed sample), and never later than now.
static int64_t touch_offset_us;
static bool touch_offset_set;
static uint64_t last_touch_mach;

static uint64_t touch_time(uint32_t mac_us) {
    static mach_timebase_info_data_t tb;
    if (!tb.denom) mach_timebase_info(&tb);
    uint64_t now = mach_absolute_time();
    int64_t local_us = (int64_t)(now * tb.numer / tb.denom / 1000);
    static uint32_t last_mac; static int64_t wraps;
    if (touch_offset_set && mac_us < last_mac && last_mac - mac_us > 0x80000000u) wraps += 0x100000000LL;
    last_mac = mac_us;
    int64_t mac = wraps + mac_us, off = local_us - mac;
    if (!touch_offset_set || off < touch_offset_us) { touch_offset_us = off; touch_offset_set = true; }
    int64_t t_us = mac + touch_offset_us;
    if (t_us > local_us) t_us = local_us;
    uint64_t t = (uint64_t)t_us * 1000 * tb.denom / tb.numer;
    if (t <= last_touch_mach) t = last_touch_mach + 1;   // strictly increasing
    last_touch_mach = t;
    return t;
}

static bool load_hid(void) {
    void *h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW);
    if (!h) return false;
#define L(v, n) if (!(*(void **)&v = dlsym(h, n))) return false;
    L(HIDClientCreate, "IOHIDEventSystemClientCreate");
    L(HIDDigitizer, "IOHIDEventCreateDigitizerEvent");
    L(HIDFinger, "IOHIDEventCreateDigitizerFingerEvent");
    L(HIDKeyboard, "IOHIDEventCreateKeyboardEvent");
    L(HIDAppend, "IOHIDEventAppendEvent");
    L(HIDSetInt, "IOHIDEventSetIntegerValue");
    L(HIDSetFloat, "IOHIDEventSetFloatValue");
    L(HIDSetSender, "IOHIDEventSetSenderID");
    L(HIDDispatch, "IOHIDEventSystemClientDispatchEvent");
#undef L
    hid = HIDClientCreate(NULL);
    return hid != NULL;
}

// Sends one hand event holding every finger that is down, plus the one that changed.
static void dispatch_touch(int changed, bool moved, uint64_t t) {
    uint32_t mask = moved ? (M_POSITION | M_ATTRIBUTE) : (M_TOUCH | M_IDENTITY);
    bool any = false;
    for (int i = 0; i < MAX_FINGERS; i++) any |= fingers[i].down;
    IOHIDEventRef hand = HIDDigitizer(NULL, t, 3, 0, 0, mask, 0, 0, 0, 0, 0, 0, 0, any, 0);
    HIDSetInt(hand, 4, 1);          // built-in
    HIDSetInt(hand, 0xB0019, 1);    // display-integrated
    for (int i = 0; i < MAX_FINGERS; i++) {
        if (!fingers[i].down && i != changed) continue;
        bool d = fingers[i].down;
        uint32_t m = i == changed ? mask : M_POSITION;
        IOHIDEventRef f = HIDFinger(NULL, t, (uint32_t)i + 2, (uint32_t)i + 2, m, fingers[i].x, fingers[i].y, 0, 0, 90, d, d, 0);
        HIDSetFloat(f, 0xB0014, d ? 5 : 0);
        HIDSetFloat(f, 0xB0015, d ? 5 : 0);
        HIDAppend(hand, f, 0);
        CFRelease(f);
    }
    HIDSetSender(hand, SENDER);
    HIDDispatch(hid, hand);
    CFRelease(hand);
}

static void apply_touch(int phase, int id, double x, double y, uint64_t t) {
    if (id < 0 || id >= MAX_FINGERS) return;
    pthread_mutex_lock(&input_lock);
    bool was = fingers[id].down;
    if (phase == ZR_TOUCH_DOWN) {
        fingers[id] = (typeof(fingers[0])){true, x, y};
        dispatch_touch(id, false, t);
    } else if (phase == ZR_TOUCH_MOVE && was) {
        fingers[id].x = x; fingers[id].y = y;
        dispatch_touch(id, true, t);
    } else if ((phase == ZR_TOUCH_UP || phase == ZR_TOUCH_CANCEL) && was) {
        fingers[id].down = false; fingers[id].x = x; fingers[id].y = y;
        dispatch_touch(id, false, t);
    }
    pthread_mutex_unlock(&input_lock);
}

static void key_event(uint32_t page, uint32_t usage, bool down) {
    IOHIDEventRef e = HIDKeyboard(NULL, mach_absolute_time(), page, usage, down, 0);
    HIDSetSender(e, SENDER);
    HIDDispatch(hid, e);
    CFRelease(e);
}

static void apply_key(uint32_t page, uint32_t usage, bool down) {
    pthread_mutex_lock(&input_lock);
    int at = -1;
    for (int i = 0; i < nkeys; i++) if (keys_down[i][0] == page && keys_down[i][1] == usage) at = i;
    if (down && at < 0 && nkeys < 16) { keys_down[nkeys][0] = page; keys_down[nkeys][1] = usage; nkeys++; key_event(page, usage, true); }
    else if (!down && at >= 0) { keys_down[at][0] = keys_down[--nkeys][0]; keys_down[at][1] = keys_down[nkeys][1]; key_event(page, usage, false); }
    pthread_mutex_unlock(&input_lock);
}

static void release_all(void) {
    pthread_mutex_lock(&input_lock);
    for (int i = 0; i < MAX_FINGERS; i++)
        if (fingers[i].down) { fingers[i].down = false; dispatch_touch(i, false, mach_absolute_time()); }
    while (nkeys) { nkeys--; key_event(keys_down[nkeys][0], keys_down[nkeys][1], false); }
    pthread_mutex_unlock(&input_lock);
}

// ---------------------------------------------------------------- session

static pthread_mutex_t sess_lock = PTHREAD_MUTEX_INITIALIZER;
static uint32_t epoch;              // current session; 0 = none
static uint8_t session_key[32];
static int media_fd = -1;
static atomic_bool want_key;
static atomic_bool stop_requested;

static void end_session(uint32_t e) {
    pthread_mutex_lock(&sess_lock);
    if (epoch == e) {
        epoch = 0;
        memset(session_key, 0, sizeof session_key);
        if (media_fd >= 0) { shutdown(media_fd, SHUT_RDWR); close(media_fd); media_fd = -1; }
    }
    pthread_mutex_unlock(&sess_lock);
    release_all();
}

// ---------------------------------------------------------------- video

#define POOL 4
static IOSurfaceRef surfaces[POOL];
static CVPixelBufferRef pixbufs[POOL];
static atomic_int inflight[POOL];
static VTCompressionSessionRef vt;
static int vw, vh;
static bool hevc;
static uint32_t frame_no;

// Encoded frames wait here for the sender thread. Freshness wins: when the queue is full the
// oldest frames are dropped and a keyframe is requested so the decoder can resync.
#define QCAP 3
typedef struct { uint8_t *data; uint32_t len; uint8_t kind; } item_t;
static item_t q[QCAP * 2];
static int qn;
static pthread_mutex_t qlock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t qcond = PTHREAD_COND_INITIALIZER;
static atomic_ullong stat_sent, stat_dropped, stat_bytes;

static void enqueue(uint8_t kind, uint8_t *data, uint32_t len, bool key) {
    pthread_mutex_lock(&qlock);
    if (key) {  // a keyframe makes everything queued before it obsolete
        for (int i = 0; i < qn; i++) { free(q[i].data); atomic_fetch_add(&stat_dropped, 1); }
        qn = 0;
    } else if (qn >= QCAP) {
        for (int i = 0; i < qn; i++) { free(q[i].data); atomic_fetch_add(&stat_dropped, 1); }
        qn = 0;
        atomic_store(&want_key, true);
        free(data);
        pthread_mutex_unlock(&qlock);
        return;
    }
    q[qn++] = (item_t){data, len, kind};
    pthread_cond_signal(&qcond);
    pthread_mutex_unlock(&qlock);
}

static void *sender(void *arg) {
    for (;;) {
        pthread_mutex_lock(&qlock);
        while (!qn) pthread_cond_wait(&qcond, &qlock);
        item_t it = q[0];
        memmove(q, q + 1, sizeof(item_t) * (size_t)--qn);
        pthread_mutex_unlock(&qlock);
        pthread_mutex_lock(&sess_lock);
        int fd = media_fd;
        uint32_t e = epoch;
        pthread_mutex_unlock(&sess_lock);
        if (fd >= 0 && send_frame(fd, it.kind, e, 0, it.data, it.len) == 0) {
            atomic_fetch_add(&stat_sent, 1);
            atomic_fetch_add(&stat_bytes, it.len);
        }
        free(it.data);
    }
    return arg;
}

static void encoded(void *ref, void *src, OSStatus st, VTEncodeInfoFlags flags, CMSampleBufferRef sb) {
    int slot = (int)(intptr_t)src;
    atomic_store(&inflight[slot], 0);
    if (st != noErr || !sb || (flags & kVTEncodeInfo_FrameDropped)) { atomic_store(&want_key, true); return; }
    CFArrayRef att = CMSampleBufferGetSampleAttachmentsArray(sb, false);
    bool key = true;
    if (att && CFArrayGetCount(att)) {
        CFDictionaryRef d = CFArrayGetValueAtIndex(att, 0);
        key = !CFDictionaryContainsKey(d, kCMSampleAttachmentKey_NotSync);
    }
    CMFormatDescriptionRef fmt = CMSampleBufferGetFormatDescription(sb);
    if (key && fmt) {
        size_t count = 0;
        OSStatus (*getps)(CMFormatDescriptionRef, size_t, const uint8_t **, size_t *, size_t *, int *) =
            hevc ? CMVideoFormatDescriptionGetHEVCParameterSetAtIndex : CMVideoFormatDescriptionGetH264ParameterSetAtIndex;
        getps(fmt, 0, NULL, NULL, &count, NULL);
        uint8_t *p = malloc(8192), *w = p + 6;
        put16(p, (uint16_t)vw); put16(p + 2, (uint16_t)vh); p[4] = hevc; p[5] = (uint8_t)count;
        for (size_t i = 0; i < count; i++) {
            const uint8_t *ps; size_t n;
            if (getps(fmt, i, &ps, &n, NULL, NULL) || w + 2 + n > p + 8192) { free(p); return; }
            put16(w, (uint16_t)n); memcpy(w + 2, ps, n); w += 2 + n;
        }
        enqueue(ZR_FORMAT, p, (uint32_t)(w - p), true);
    }
    CMBlockBufferRef bb = CMSampleBufferGetDataBuffer(sb);
    size_t n = CMBlockBufferGetDataLength(bb);
    if (n > ZR_MEDIA_MAX - 16) { atomic_store(&want_key, true); return; }
    uint8_t *p = malloc(16 + n);
    CMTime pts = CMSampleBufferGetPresentationTimeStamp(sb);
    p[0] = key; p[1] = p[2] = p[3] = 0;
    put32(p + 4, frame_no++);
    put64(p + 8, (uint64_t)(CMTimeGetSeconds(pts) * 1e6));
    CMBlockBufferCopyDataBytes(bb, 0, n, p + 16);
    enqueue(ZR_VIDEO, p, (uint32_t)(16 + n), false);
}

static void num(CFMutableDictionaryRef d, CFStringRef k, int32_t v) {
    CFNumberRef n = CFNumberCreate(NULL, kCFNumberSInt32Type, &v);
    CFDictionarySetValue(d, k, n);
    CFRelease(n);
}

static int setprop(CFStringRef k, CFTypeRef v) {
    OSStatus s = VTSessionSetProperty(vt, k, v);
    if (s) {
        char b[128] = "";
        CFStringGetCString(k, b, sizeof b, kCFStringEncodingUTF8);
        logm("encoder refused %s: %d", b, (int)s);
    }
    return s;
}

static int setnum(CFStringRef k, int32_t v) {
    CFNumberRef n = CFNumberCreate(NULL, kCFNumberSInt32Type, &v);
    int s = setprop(k, n);
    CFRelease(n);
    return s;
}

static bool start_encoder(int w, int h, int bitrate) {
    vw = w; vh = h;
    for (int i = 0; i < POOL; i++) {
        CFMutableDictionaryRef p = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        num(p, kIOSurfaceWidth, w); num(p, kIOSurfaceHeight, h);
        num(p, kIOSurfaceBytesPerElement, 4); num(p, kIOSurfacePixelFormat, 'BGRA');
        surfaces[i] = IOSurfaceCreate(p);
        CFRelease(p);
        if (!surfaces[i]) { logm("IOSurfaceCreate failed"); return false; }
        CVReturn cr = CVPixelBufferCreateWithIOSurface(NULL, surfaces[i], NULL, &pixbufs[i]);
        if (cr) { logm("CVPixelBufferCreateWithIOSurface %d", cr); return false; }
    }
    CFMutableDictionaryRef spec = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    if (!hevc) CFDictionarySetValue(spec, kVTVideoEncoderSpecification_EnableLowLatencyRateControl, kCFBooleanTrue);  // H.264 only on iOS 16 (-12902 for HEVC)
    OSStatus s = VTCompressionSessionCreate(NULL, w, h, hevc ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264, spec, NULL, NULL, encoded, NULL, &vt);
    CFRelease(spec);
    if (s) { logm("VTCompressionSessionCreate %d", (int)s); return false; }
    CFBooleanRef hw = NULL;
    VTSessionCopyProperty(vt, CFSTR("UsingHardwareAcceleratedVideoEncoder"), NULL, &hw);
    logm("encoder %s %dx%d hardware=%s", hevc ? "hevc" : "h264", w, h, hw == kCFBooleanTrue ? "yes" : hw ? "no" : "unknown");
    if (hw) CFRelease(hw);
    setprop(kVTCompressionPropertyKey_RealTime, kCFBooleanTrue);
    setprop(kVTCompressionPropertyKey_ProfileLevel, hevc ? kVTProfileLevel_HEVC_Main_AutoLevel : kVTProfileLevel_H264_High_AutoLevel);
    setprop(kVTCompressionPropertyKey_AllowFrameReordering, kCFBooleanFalse);
    setnum(kVTCompressionPropertyKey_ExpectedFrameRate, 60);
    setnum(kVTCompressionPropertyKey_MaxKeyFrameInterval, 600);
    setnum(kVTCompressionPropertyKey_AverageBitRate, bitrate);
    VTCompressionSessionPrepareToEncodeFrames(vt);
    return true;
}

static uint64_t grid_hash(IOSurfaceRef s) {
    IOSurfaceLock(s, kIOSurfaceLockReadOnly, NULL);
    const uint8_t *b = IOSurfaceGetBaseAddress(s);
    size_t stride = IOSurfaceGetBytesPerRow(s);
    uint64_t x = 1469598103934665603ULL;
    for (int y = 3; y < vh; y += 20)
        for (int c = 3; c < vw; c += 20) { x ^= *(const uint32_t *)(b + (size_t)y * stride + (size_t)c * 4); x *= 1099511628211ULL; }
    IOSurfaceUnlock(s, kIOSurfaceLockReadOnly, NULL);
    return x;
}

static atomic_ullong stat_captures, stat_fresh, stat_pool_full, stat_cap_us;

// Captures back to back while a session streams; only frames whose content changed are encoded,
// plus one frame a second so a static screen still refreshes.
static void *capture_loop(void *arg) {
    CFStringRef lcd = CFSTR("LCD");
    uint64_t last = 0;
    double lastSent = 0;
    int slot = 0;
    for (;;) {
        pthread_mutex_lock(&sess_lock);
        bool live = epoch && media_fd >= 0;
        pthread_mutex_unlock(&sess_lock);
        if (!live) { usleep(50000); last = 0; continue; }
        double t0 = now_ms();
        int s = -1;
        for (int i = 0; i < POOL; i++) { int k = (slot + i) % POOL; if (!atomic_load(&inflight[k])) { s = k; break; } }
        if (s < 0) { atomic_fetch_add(&stat_pool_full, 1); usleep(1000); continue; }
        CARenderServerRenderDisplay(0, lcd, surfaces[s], 0, 0);
        atomic_fetch_add(&stat_cap_us, (unsigned long long)((now_ms() - t0) * 1000));
        atomic_fetch_add(&stat_captures, 1);
        uint64_t hsh = grid_hash(surfaces[s]);
        bool force = atomic_exchange(&want_key, false);
        if (hsh != last || force || t0 - lastSent > 1000) {
            last = hsh; lastSent = t0;
            atomic_fetch_add(&stat_fresh, 1);
            atomic_store(&inflight[s], 1);
            slot = (s + 1) % POOL;
            CFDictionaryRef props = NULL;
            if (force) {
                const void *k = kVTEncodeFrameOptionKey_ForceKeyFrame, *v = kCFBooleanTrue;
                props = CFDictionaryCreate(NULL, &k, &v, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
            }
            OSStatus st = VTCompressionSessionEncodeFrame(vt, pixbufs[s], CMTimeMake((int64_t)(t0 * 1000), 1000000), kCMTimeInvalid,
                                                          props, (void *)(intptr_t)s, NULL);
            if (props) CFRelease(props);
            if (st) { atomic_store(&inflight[s], 0); atomic_store(&want_key, true); }
        }
        double spent = now_ms() - t0;
        if (spent < 7.5) usleep((useconds_t)((7.5 - spent) * 1000));
    }
    return arg;
}

// ---------------------------------------------------------------- control connection

static char device_name[128] = "iPhone";

static void stats_json(char *out, size_t n) {
    snprintf(out, n, "{\"pool_full\":%llu,\"cap_us\":%llu,\"captures\":%llu,\"fresh\":%llu,\"sent\":%llu,\"dropped\":%llu,\"bytes\":%llu,\"width\":%d,\"height\":%d}",
             atomic_load(&stat_pool_full), atomic_load(&stat_cap_us), atomic_load(&stat_captures), atomic_load(&stat_fresh), atomic_load(&stat_sent),
             atomic_load(&stat_dropped), atomic_load(&stat_bytes), vw, vh);
}

// Authenticated control messages carry a 16-byte tag: HMAC(session key, header || body), truncated.
static bool verify_tag(const uint8_t key[32], const uint8_t hdr[ZR_HEADER], const uint8_t *buf, uint32_t len) {
    if (len < ZR_TAG) return false;
    uint8_t h2[ZR_HEADER], mac[32];
    memcpy(h2, hdr, ZR_HEADER);
    put32(h2 + 12, len - ZR_TAG);
    const void *parts[] = {h2, buf};
    size_t lens[] = {ZR_HEADER, len - ZR_TAG};
    hmac(key, 32, parts, lens, 2, mac);
    return timingsafe_bcmp(mac, buf + len - ZR_TAG, ZR_TAG) == 0;
}

static void *control(void *arg) {
    int fd = (int)(intptr_t)arg;
    uint8_t hdr[ZR_HEADER], buf[ZR_CONTROL_MAX];
    uint32_t len, my_epoch = 0, last_seq = 0;
    uint8_t skey[32];
    struct timeval tv = {10, 0};
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);

    // 1. HELLO: binary payload { client_id[32 ascii hex], nonce_c[32] }
    int k = recv_frame(fd, hdr, buf, sizeof buf, &len);
    if (k != ZR_HELLO || len != 64) goto out;
    char cid[33];
    memcpy(cid, buf, 32); cid[32] = 0;
    uint8_t nc[32], np[32], key[32];
    memcpy(nc, buf + 32, 32);
    arc4random_buf(np, 32);
    bool paired = load_key(cid, key);
    // HELLO_ACK: { status u8 (0 ok, 1 not paired), nonce_p[32], name }
    uint8_t ack[1 + 32 + 128];
    ack[0] = paired ? 0 : 1;
    memcpy(ack + 1, np, 32);
    size_t nl = strlen(device_name);
    memcpy(ack + 33, device_name, nl);
    if (send_frame(fd, ZR_HELLO_ACK, 0, 0, ack, (uint32_t)(33 + nl)) || !paired) goto out;

    // 2. AUTH: HMAC(K, "zrc-auth-mac" || nonce_c || nonce_p || client_id)
    k = recv_frame(fd, hdr, buf, sizeof buf, &len);
    if (k != ZR_AUTH || len != 32) goto out;
    {
        const void *p[] = {"zrc-auth-mac", nc, np, cid};
        size_t l[] = {12, 32, 32, 32};
        uint8_t expect[32];
        hmac(key, 32, p, l, 4, expect);
        if (timingsafe_bcmp(expect, buf, 32)) {
            send_frame(fd, ZR_ERROR, 0, 0, "auth", 4);
            logm("rejected a client with a wrong key");
            goto out;
        }
        const void *p2[] = {"zrc-auth-phone", nc, np};
        size_t l2[] = {14, 32, 32};
        uint8_t proof[32];
        hmac(key, 32, p2, l2, 3, proof);
        const void *p3[] = {"zrc-session", nc, np};
        size_t l3[] = {11, 32, 32};
        hmac(key, 32, p3, l3, 3, skey);
        memset(key, 0, sizeof key);

        // A new authenticated session replaces the old one, which loses its input immediately.
        pthread_mutex_lock(&sess_lock);
        uint32_t old = epoch;
        pthread_mutex_unlock(&sess_lock);
        if (old) end_session(old);
        pthread_mutex_lock(&sess_lock);
        static uint32_t counter;
        my_epoch = epoch = ++counter;
        memcpy(session_key, skey, 32);
        pthread_mutex_unlock(&sess_lock);
        atomic_store(&stop_requested, false);
        pthread_mutex_lock(&input_lock); touch_offset_set = false; pthread_mutex_unlock(&input_lock);
        uint8_t ok[32 + 4];
        memcpy(ok, proof, 32);
        put32(ok + 32, my_epoch);
        if (send_frame(fd, ZR_AUTH_OK, my_epoch, 0, ok, sizeof ok)) goto out;
        logm("session %u started", my_epoch);
    }

    tv.tv_sec = 5;  // the Mac sends PING every second; silence means it is gone
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
    for (;;) {
        k = recv_frame(fd, hdr, buf, sizeof buf, &len);
        if (k < 0) break;
        pthread_mutex_lock(&sess_lock);
        bool current = epoch == my_epoch;
        pthread_mutex_unlock(&sess_lock);
        if (!current) break;
        uint32_t seq = get32(hdr + 8);
        if (get32(hdr + 4) != my_epoch || seq <= last_seq || !verify_tag(skey, hdr, buf, len)) {
            logm("session %u: rejected a message (kind %d, seq %u)", my_epoch, k, seq);
            break;
        }
        last_seq = seq;
        uint32_t body = len - ZR_TAG;
        switch (k) {
        case ZR_TOUCH:
            for (uint32_t o = 0; o + 10 <= body; o += 10)
                apply_touch(buf[o], buf[o + 1], get16(buf + o + 2) / 65535.0, get16(buf + o + 4) / 65535.0, touch_time(get32(buf + o + 6)));
            break;
        case ZR_KEY:
            if (body == 5) apply_key(get16(buf), get16(buf + 2), buf[4]);
            break;
        case ZR_RELEASE_ALL: release_all(); break;
        case ZR_KEYFRAME: atomic_store(&want_key, true); break;
        case ZR_PING: {
            uint8_t pong[16 + 512];
            memcpy(pong, buf, body < 8 ? body : 8);
            put64(pong + 8, (uint64_t)(now_ms() * 1000));
            char js[512];
            stats_json(js, sizeof js);
            size_t jl = strlen(js);
            memcpy(pong + 16, js, jl);
            if (send_frame(fd, ZR_PONG, my_epoch, 0, pong, (uint32_t)(16 + jl))) goto end;
            break;
        }
        default: goto end;
        }
    }
end:
    if (my_epoch) { end_session(my_epoch); logm("session %u ended", my_epoch); }
out:
    memset(skey, 0, sizeof skey);
    close(fd);
    return NULL;
}

// Media connection: MEDIA_OPEN { epoch u32, tag[32] = HMAC(session key, "zrc-media" || epoch) }.
static void *media_accept(void *arg) {
    int fd = (int)(intptr_t)arg;
    uint8_t hdr[ZR_HEADER], buf[64];
    uint32_t len;
    struct timeval tv = {5, 0};
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
    if (recv_frame(fd, hdr, buf, sizeof buf, &len) != ZR_MEDIA_OPEN || len != 36) { close(fd); return NULL; }
    uint32_t e = get32(buf);
    pthread_mutex_lock(&sess_lock);
    bool ok = false;
    if (epoch && e == epoch) {
        uint8_t eb[4], mac[32];
        put32(eb, e);
        const void *p[] = {"zrc-media", eb};
        size_t l[] = {9, 4};
        hmac(session_key, 32, p, l, 2, mac);
        ok = timingsafe_bcmp(mac, buf + 4, 32) == 0;
    }
    if (ok) {
        if (media_fd >= 0) close(media_fd);
        media_fd = fd;
        int one = 1, sz = 4 << 20;
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
        setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &sz, sizeof sz);
        tv.tv_sec = 2;
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof tv);
        atomic_store(&want_key, true);
    }
    pthread_mutex_unlock(&sess_lock);
    if (!ok) { send_frame(fd, ZR_ERROR, 0, 0, "auth", 4); close(fd); }
    return NULL;
}

static int listen_local(int port) {
    int s = socket(AF_INET, SOCK_STREAM, 0), one = 1;
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    struct sockaddr_in a = {.sin_family = AF_INET, .sin_port = htons(port), .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
    if (bind(s, (struct sockaddr *)&a, sizeof a) || listen(s, 4)) { logm("listen %d: %s", port, strerror(errno)); exit(1); }
    return s;
}

static void *acceptor(void *arg) {
    int port = (int)(intptr_t)arg, s = listen_local(port);
    for (;;) {
        int c = accept(s, NULL, NULL);
        if (c < 0) { if (errno == EINTR) continue; usleep(100000); continue; }
        int one = 1;
        setsockopt(c, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
        setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
        pthread_t t;
        pthread_create(&t, NULL, port == ZR_PORT_CONTROL ? control : media_accept, (void *)(intptr_t)c);
        pthread_detach(t);
    }
    return NULL;
}

// "Stop control" from the phone: `zircon-rcctl stop` sends SIGUSR1 (only root can signal this
// root process). The control thread ends the session on its next wakeup; input is released here.
static void on_stop(int sig) { atomic_store(&stop_requested, true); }

static void *stop_watch(void *arg) {
    for (;;) {
        if (atomic_load(&stop_requested)) {
            release_all();
            pthread_mutex_lock(&sess_lock);
            uint32_t e = epoch;
            pthread_mutex_unlock(&sess_lock);
            if (e) { end_session(e); logm("control stopped on the phone"); }
            atomic_store(&stop_requested, false);
        }
        usleep(50000);
    }
    return arg;
}

static void load_roothide(void) {
    void *rh = dlopen("@executable_path/../../lib/libroothide.dylib", RTLD_NOW);
    jbroot_fn = dlsym(rh ? rh : RTLD_DEFAULT, "jbroot");
}

int main(int argc, char **argv) {
    if (argc == 1 && !getenv("ZRC_JB_FIRST")) {
        signal(SIGPIPE, SIG_IGN);
        if (!load_hid()) { logm("HID event system unavailable"); return 1; }
        hevc = !getenv("ZRC_H264");
        int bitrate = getenv("ZRC_BITRATE") ? atoi(getenv("ZRC_BITRATE")) : 24000000;
        if (!start_encoder(1284, 2778, bitrate)) return 1;
        load_roothide();
        if (!jbroot_fn) { logm("libroothide not found"); return 1; }
        pthread_t t;
        pthread_create(&t, NULL, sender, NULL);
        pthread_create(&t, NULL, capture_loop, NULL);
        signal(SIGUSR1, on_stop);
        pthread_create(&t, NULL, stop_watch, NULL);
        pthread_create(&t, NULL, acceptor, (void *)(intptr_t)ZR_PORT_MEDIA);
        acceptor((void *)(intptr_t)ZR_PORT_CONTROL);
        return 0;
    }
    fprintf(stderr, "usage: zircon-rcd (started by launchd; see zircon-rcctl)\n");
    return 2;
}
