#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <objc/message.h>
#include <pthread.h>
#include <stdatomic.h>
#include "snd.h"

#define NBUF 10
#define FRAMES 512
#define TAPPROP 'qtob'
#define TAPFLAG 0x800

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static AudioQueueRef aq;
static id tap;
static void (*sink)(const void *, uint32_t);
static atomic_ullong sndb;

static double left, then, hush;

static void got(void *ref, AudioQueueRef q, AudioQueueBufferRef b, const AudioTimeStamp *t, UInt32 n, const AudioStreamPacketDescription *d)
{
    int16_t *v = b->mAudioData;
    int p = 0;
    for (UInt32 i = 0; i < b->mAudioDataByteSize / 2; i++) if (abs(v[i]) > p) p = abs(v[i]);
    atomic_fetch_add(&sndb, b->mAudioDataByteSize);
    double now = CFAbsoluteTimeGetCurrent(), k = b->mAudioDataByteSize / 4;
    left += (now - then) * 44100 * 1.03;
    if (left > 8820) left = 8820;
    then = now;
    hush = p ? 0 : hush + k;
    if (k && left >= k && hush < 44100) {
        left -= k;
        sink(b->mAudioData, b->mAudioDataByteSize);
    }
    AudioQueueEnqueueBuffer(q, b, 0, NULL);
}

static id mktap(AVAudioFormat *f)
{
    Class dc = NSClassFromString(@"ATAudioTapDescription"), tc = NSClassFromString(@"ATAudioTap");
    SEL di = NSSelectorFromString(@"initScreenSharingTapWithFormat:"), ti = NSSelectorFromString(@"initWithTapDescription:");
    SEL sh = NSSelectorFromString(@"setScreenSharingHost:");
    if (![dc instancesRespondToSelector:di] || ![tc instancesRespondToSelector:ti]) return nil;
    id d = ((id (*)(id, SEL, id))objc_msgSend)([dc alloc], di, f);
    id t = d ? ((id (*)(id, SEL, id))objc_msgSend)([tc alloc], ti, d) : nil;
    if ([t respondsToSelector:sh]) ((void (*)(id, SEL, BOOL))objc_msgSend)(t, sh, YES);
    return t;
}

static void wipe(void)
{
    if (aq) AudioQueueDispose(aq, true);
    aq = NULL;
    tap = nil;
}

static OSStatus make(void)
{
    AudioStreamBasicDescription f = {44100, kAudioFormatLinearPCM, kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, 4, 1, 4, 2, 16, 0};
    OSStatus s = AudioQueueNewInput(&f, got, NULL, NULL, NULL, TAPFLAG, &aq);
    if (s) return s;
    tap = mktap([[AVAudioFormat alloc] initWithStreamDescription:&f]);
    if (!tap) return -1;
    s = AudioQueueSetProperty(aq, TAPPROP, (__bridge void *)tap, sizeof(void *));
    for (int i = 0; i < NBUF && !s; i++) {
        AudioQueueBufferRef b;
        s = AudioQueueAllocateBuffer(aq, FRAMES * 4, &b);
        if (!s) s = AudioQueueEnqueueBuffer(aq, b, 0, NULL);
    }
    return s ? s : AudioQueueStart(aq, NULL);
}

static unsigned long long seen;
static double last;
static int bad;
static bool want;
atomic_int sndre;

void sndchk(void)
{
    @autoreleasepool {
        double now = CFAbsoluteTimeGetCurrent();
        unsigned long long n = atomic_load(&sndb) / 4;
        double r = last ? (double)(n - seen) / (now - last) / 44100 : 1;
        seen = n;
        last = now;
        pthread_mutex_lock(&lock);
        if (!want) {
            bad = 0;
        } else if (r > 0.7 && r < 1.4) {
            bad = 0;
        } else if (++bad >= (r > 1.4 ? 1 : 2)) {
            bad = -3;
            atomic_fetch_add(&sndre, 1);
            wipe();
            if (make()) wipe();
        }
        pthread_mutex_unlock(&lock);
    }
}

bool sndup(void (*out)(const void *, uint32_t))
{
    @autoreleasepool {
        pthread_mutex_lock(&lock);
        want = true;
        if (!aq) {
            sink = out;
            OSStatus s = make();
            if (s) {
                fprintf(stderr, "zircon-rcd: audio %d\n", (int)s);
                wipe();
            }
        }
        bool ok = aq != NULL;
        pthread_mutex_unlock(&lock);
        return ok;
    }
}

void snddn(void)
{
    @autoreleasepool {
        pthread_mutex_lock(&lock);
        want = false;
        wipe();
        pthread_mutex_unlock(&lock);
    }
}
