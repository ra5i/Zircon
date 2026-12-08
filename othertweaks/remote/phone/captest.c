// zircon-rc-captest: does whole-display capture work on this iPhone, and how fast?
//
//   zircon-rc-captest WIDTH HEIGHT FRAMES [OUT.bmp|-] [DISPLAY] [WAIT_MS]
//
// Signature of CARenderServerRenderDisplay, from disassembly of QuartzCore in the iOS 16.1.2
// (20B110) dyld cache: five arguments (mach_port_t server, 0 = look it up; CFStringRef display,
// non-null; IOSurfaceRef surface, type-checked; int32 x; int32 y) and a bool result.
// The BMP is a one-off diagnostic image, not the streaming path.
#include <CoreFoundation/CoreFoundation.h>
#include <IOSurface/IOSurfaceRef.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

extern bool CARenderServerRenderDisplay(mach_port_t server, CFStringRef display, IOSurfaceRef surface, int32_t x, int32_t y);

static double ms(uint64_t t) {
    static mach_timebase_info_data_t tb;
    if (!tb.denom) mach_timebase_info(&tb);
    return (double)t * tb.numer / tb.denom / 1e6;
}

static void num(CFMutableDictionaryRef d, CFStringRef k, int32_t v) {
    CFNumberRef n = CFNumberCreate(NULL, kCFNumberSInt32Type, &v);
    CFDictionarySetValue(d, k, n);
    CFRelease(n);
}

static int write_bmp(const char *path, IOSurfaceRef s, int w, int h) {
    FILE *f = fopen(path, "wb");
    if (!f) return -1;
    uint32_t row = (uint32_t)w * 4, size = 54 + row * (uint32_t)h;
    uint8_t hdr[54] = {'B', 'M'};
    *(uint32_t *)(hdr + 2) = size; *(uint32_t *)(hdr + 10) = 54; *(uint32_t *)(hdr + 14) = 40;
    *(int32_t *)(hdr + 18) = w; *(int32_t *)(hdr + 22) = -h;  // top-down
    *(uint16_t *)(hdr + 26) = 1; *(uint16_t *)(hdr + 28) = 32;
    fwrite(hdr, 1, 54, f);
    const uint8_t *base = IOSurfaceGetBaseAddress(s);
    size_t stride = IOSurfaceGetBytesPerRow(s);
    for (int y = 0; y < h; y++) fwrite(base + (size_t)y * stride, 1, row, f);
    return fclose(f);
}

int main(int argc, char **argv) {
    if (argc < 4) { fprintf(stderr, "usage: %s WIDTH HEIGHT FRAMES [OUT.bmp] [DISPLAY]\n", argv[0]); return 2; }
    int w = atoi(argv[1]), h = atoi(argv[2]), frames = atoi(argv[3]);
    const char *out = argc > 4 && strcmp(argv[4], "-") ? argv[4] : NULL;
    int wait_ms = argc > 6 ? atoi(argv[6]) : 0;
    CFStringRef display = CFStringCreateWithCString(NULL, argc > 5 ? argv[5] : "LCD", kCFStringEncodingUTF8);
    if (w <= 0 || h <= 0 || w > 8192 || h > 8192 || frames <= 0 || frames > 10000) { fprintf(stderr, "bad size\n"); return 2; }

    CFMutableDictionaryRef p = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    num(p, kIOSurfaceWidth, w); num(p, kIOSurfaceHeight, h);
    num(p, kIOSurfaceBytesPerElement, 4); num(p, kIOSurfacePixelFormat, 'BGRA');
    IOSurfaceRef s = IOSurfaceCreate(p);
    CFRelease(p);
    if (!s) { fprintf(stderr, "IOSurfaceCreate failed\n"); return 1; }

    double first = 0, total = 0, worst = 0;
    int okcount = 0;
    for (int i = 0; i < frames; i++) {
        uint64_t t0 = mach_absolute_time();
        bool ok = CARenderServerRenderDisplay(0, display, s, 0, 0);
        double d = ms(mach_absolute_time() - t0);
        if (i == 0) first = d;
        total += d; if (d > worst) worst = d;
        okcount += ok;
    }
    if (wait_ms > 0) usleep((useconds_t)wait_ms * 1000);  // the render may complete after the call returns
    IOSurfaceLock(s, kIOSurfaceLockReadOnly, NULL);
    const uint8_t *base = IOSurfaceGetBaseAddress(s);
    size_t stride = IOSurfaceGetBytesPerRow(s), nonzero = 0;
    for (int y = 0; y < h; y += 16)
        for (int x = 0; x < w; x += 16) { const uint8_t *px = base + (size_t)y * stride + (size_t)x * 4; nonzero += (px[0] | px[1] | px[2]) != 0; }
    size_t samples = (size_t)((h + 15) / 16) * (size_t)((w + 15) / 16);
    printf("{\"width\":%d,\"height\":%d,\"stride\":%zu,\"frames\":%d,\"ok\":%d,\"first_ms\":%.3f,\"mean_ms\":%.3f,\"max_ms\":%.3f,"
           "\"nonblack_samples\":%zu,\"samples\":%zu}\n", w, h, stride, frames, okcount, first, total / frames, worst, nonzero, samples);
    if (out && write_bmp(out, s, w, h) != 0) perror("bmp");
    IOSurfaceUnlock(s, kIOSurfaceLockReadOnly, NULL);
    CFRelease(s);
    return okcount == frames ? 0 : 1;
}
