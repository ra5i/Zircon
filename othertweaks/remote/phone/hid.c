#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <mach/mach_time.h>
#include <pthread.h>
#include "hid.h"

typedef struct __IOHIDEvent *Ev;
typedef struct __IOHIDEventSystemClient *Cli;

static Cli (*mkcli)(CFAllocatorRef);
static Ev (*mkdig)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t,
                   double, double, double, double, double, Boolean, Boolean, uint32_t);
static Ev (*mkfin)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t,
                   double, double, double, double, double, Boolean, Boolean, uint32_t);
static Ev (*mkkey)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, Boolean, uint32_t);
static void (*addev)(Ev, Ev, uint32_t);
static void (*setint)(Ev, uint32_t, int);
static void (*setflt)(Ev, uint32_t, double);
static void (*setsnd)(Ev, uint64_t);
static void (*send)(Cli, Ev);
static Cli cli;

#define SENDER 0x8000000817319372ULL
#define FING 5
#define KEYS 16

enum { M_TOUCH = 2, M_POS = 4, M_ID = 32, M_ATTR = 64 };
enum { F_BUILT = 4, F_DISP = 0xB0019, F_MAJOR = 0xB0014, F_MINOR = 0xB0015 };

static struct { bool down; double x, y; } fing[FING];
static uint32_t keys[KEYS][2];
static int nkey;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

static int64_t shift;
static bool shifted;
static uint64_t lastt;

static uint64_t when(uint32_t macus)
{
    static mach_timebase_info_data_t tb;
    static uint32_t lastmac;
    static int64_t wraps;
    if (!tb.denom) mach_timebase_info(&tb);
    int64_t now = (int64_t)(mach_absolute_time() * tb.numer / tb.denom / 1000);
    if (shifted && macus < lastmac && lastmac - macus > 0x80000000u) wraps += 0x100000000LL;
    lastmac = macus;
    int64_t mac = wraps + macus, off = now - mac;
    if (!shifted || off < shift) {
        shift = off;
        shifted = true;
    }
    int64_t at = mac + shift;
    if (at > now) at = now;
    uint64_t t = (uint64_t)at * 1000 * tb.denom / tb.numer;
    if (t <= lastt) t = lastt + 1;
    lastt = t;
    return t;
}

void hidrst(void)
{
    pthread_mutex_lock(&lock);
    shifted = false;
    pthread_mutex_unlock(&lock);
}

bool hidup(void)
{
    void *h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW);
    if (!h) return false;
#define LOAD(v, n) if (!(*(void **)&v = dlsym(h, n))) return false;
    LOAD(mkcli, "IOHIDEventSystemClientCreate")
    LOAD(mkdig, "IOHIDEventCreateDigitizerEvent")
    LOAD(mkfin, "IOHIDEventCreateDigitizerFingerEvent")
    LOAD(mkkey, "IOHIDEventCreateKeyboardEvent")
    LOAD(addev, "IOHIDEventAppendEvent")
    LOAD(setint, "IOHIDEventSetIntegerValue")
    LOAD(setflt, "IOHIDEventSetFloatValue")
    LOAD(setsnd, "IOHIDEventSetSenderID")
    LOAD(send, "IOHIDEventSystemClientDispatchEvent")
#undef LOAD
    cli = mkcli(NULL);
    return cli != NULL;
}

static void post(int id, bool moved, uint64_t t)
{
    uint32_t mask = moved ? (M_POS | M_ATTR) : (M_TOUCH | M_ID);
    bool any = false;
    for (int i = 0; i < FING; i++) any |= fing[i].down;
    Ev hand = mkdig(NULL, t, 3, 0, 0, mask, 0, 0, 0, 0, 0, 0, 0, any, 0);
    setint(hand, F_BUILT, 1);
    setint(hand, F_DISP, 1);
    for (int i = 0; i < FING; i++) {
        if (!fing[i].down && i != id) continue;
        bool d = fing[i].down;
        uint32_t m = i == id ? mask : M_POS;
        Ev f = mkfin(NULL, t, (uint32_t)i + 2, (uint32_t)i + 2, m, fing[i].x, fing[i].y, 0, 0, 90, d, d, 0);
        setflt(f, F_MAJOR, d ? 5 : 0);
        setflt(f, F_MINOR, d ? 5 : 0);
        addev(hand, f, 0);
        CFRelease(f);
    }
    setsnd(hand, SENDER);
    send(cli, hand);
    CFRelease(hand);
}

void touch(int phase, int id, double x, double y, uint32_t macus)
{
    if (id < 0 || id >= FING) return;
    pthread_mutex_lock(&lock);
    uint64_t t = when(macus);
    bool was = fing[id].down;
    if (phase == 0) {
        fing[id].down = true;
        fing[id].x = x;
        fing[id].y = y;
        post(id, false, t);
    } else if (phase == 1 && was) {
        fing[id].x = x;
        fing[id].y = y;
        post(id, true, t);
    } else if ((phase == 2 || phase == 3) && was) {
        fing[id].down = false;
        fing[id].x = x;
        fing[id].y = y;
        post(id, false, t);
    }
    pthread_mutex_unlock(&lock);
}

static void kpost(uint32_t page, uint32_t use, bool down)
{
    Ev e = mkkey(NULL, mach_absolute_time(), page, use, down, 0);
    setsnd(e, SENDER);
    send(cli, e);
    CFRelease(e);
}

void keyev(uint32_t page, uint32_t use, bool down)
{
    pthread_mutex_lock(&lock);
    int at = -1;
    for (int i = 0; i < nkey; i++)
        if (keys[i][0] == page && keys[i][1] == use) at = i;
    if (down && at < 0 && nkey < KEYS) {
        keys[nkey][0] = page;
        keys[nkey][1] = use;
        nkey++;
        kpost(page, use, true);
    } else if (!down && at >= 0) {
        keys[at][0] = keys[--nkey][0];
        keys[at][1] = keys[nkey][1];
        kpost(page, use, false);
    }
    pthread_mutex_unlock(&lock);
}

void relall(void)
{
    pthread_mutex_lock(&lock);
    for (int i = 0; i < FING; i++) {
        if (!fing[i].down) continue;
        fing[i].down = false;
        post(i, false, mach_absolute_time());
    }
    while (nkey) {
        nkey--;
        kpost(keys[nkey][0], keys[nkey][1], false);
    }
    pthread_mutex_unlock(&lock);
}
