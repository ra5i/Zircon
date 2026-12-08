// zircon-rc-fpstest: how many distinct frames per second can whole-display capture deliver?
//   zircon-rc-fpstest SECONDS [WIDTH HEIGHT]
// Captures back to back and hashes a sparse pixel grid; a frame counts as fresh when its hash
// differs from the previous one. Only meaningful while the screen changes every refresh.
#include <CoreFoundation/CoreFoundation.h>
#include <IOSurface/IOSurfaceRef.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>

extern bool CARenderServerRenderDisplay(mach_port_t, CFStringRef, IOSurfaceRef, int32_t, int32_t);

static double now_ms(void) {
    static mach_timebase_info_data_t tb;
    if (!tb.denom) mach_timebase_info(&tb);
    return (double)mach_absolute_time() * tb.numer / tb.denom / 1e6;
}

static void num(CFMutableDictionaryRef d, CFStringRef k, int32_t v) {
    CFNumberRef n = CFNumberCreate(NULL, kCFNumberSInt32Type, &v);
    CFDictionarySetValue(d, k, n);
    CFRelease(n);
}

static uint64_t grid_hash(IOSurfaceRef s, int w, int h) {
    IOSurfaceLock(s, kIOSurfaceLockReadOnly, NULL);
    const uint8_t *b = IOSurfaceGetBaseAddress(s);
    size_t stride = IOSurfaceGetBytesPerRow(s);
    uint64_t x = 1469598103934665603ULL;
    for (int y = 4; y < h; y += 24)
        for (int c = 4; c < w; c += 24) { x ^= *(const uint32_t *)(b + (size_t)y * stride + (size_t)c * 4); x *= 1099511628211ULL; }
    IOSurfaceUnlock(s, kIOSurfaceLockReadOnly, NULL);
    return x;
}

int main(int argc, char **argv) {
    double secs = argc > 1 ? atof(argv[1]) : 5;
    int w = argc > 3 ? atoi(argv[2]) : 1284, h = argc > 3 ? atoi(argv[3]) : 2778;
    CFMutableDictionaryRef p = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    num(p, kIOSurfaceWidth, w); num(p, kIOSurfaceHeight, h);
    num(p, kIOSurfaceBytesPerElement, 4); num(p, kIOSurfacePixelFormat, 'BGRA');
    IOSurfaceRef s = IOSurfaceCreate(p);
    if (!s) return 1;
    CFStringRef lcd = CFSTR("LCD");
    int calls = 0, fresh = 0, gaps = 0;
    uint64_t last = 0;
    double t0 = now_ms(), lastFresh = t0, worstGap = 0, capTotal = 0, capMax = 0;
    while (now_ms() - t0 < secs * 1000) {
        double a = now_ms();
        CARenderServerRenderDisplay(0, lcd, s, 0, 0);
        double d = now_ms() - a;
        capTotal += d; if (d > capMax) capMax = d;
        calls++;
        uint64_t hsh = grid_hash(s, w, h);
        if (hsh != last) {
            double t = now_ms();
            if (fresh) { double g = t - lastFresh; if (g > worstGap) worstGap = g; if (g > 25) gaps++; }
            fresh++; lastFresh = t; last = hsh;
        }
    }
    double el = (now_ms() - t0) / 1000;
    printf("{\"seconds\":%.2f,\"size\":\"%dx%d\",\"captures_per_s\":%.1f,\"fresh_per_s\":%.1f,\"capture_mean_ms\":%.2f,"
           "\"capture_max_ms\":%.2f,\"worst_fresh_gap_ms\":%.1f,\"gaps_over_25ms\":%d}\n",
           el, w, h, calls / el, fresh / el, capTotal / calls, capMax, worstGap, gaps);
    return 0;
}
