// "enum case" value for ActivityKit.ActivityState.stale (iOS 16.2+).
// Swift clients load this Int32 tag and compare it with ActivityState values.
// iOS 16.1 never reports .stale, so a sentinel no real tag uses is correct there.
// iOS 16.1.2 tags (read from the 20B110 cache): active=0, ended=1, dismissed=2;
// the enum is one byte, 3..255 are extra inhabitants (3 = Optional.none).
// 255 is used: whether the runtime truncates the tag or encodes it as an extra
// inhabitant (255-3=252 -> byte 3+252), the stored byte is 0xFF either way,
// which matches no case and no Optional encoding in normal use.
// On iOS 16.2+ the real tag is copied in at load time so comparisons stay right.
#include <dlfcn.h>
#include <stdint.h>

__attribute__((visibility("default"))) int32_t zircon_activitystate_stale_case = 255;

__attribute__((constructor)) static void zircon_init_stale_case(void) {
    void *ak = dlopen("/System/Library/Frameworks/ActivityKit.framework/ActivityKit", RTLD_NOLOAD | RTLD_LAZY);
    if (!ak) return;
    const int32_t *real = (const int32_t *)dlsym(ak, "$s11ActivityKit0A5StateO5staleyA2CmFWC");
    if (real) zircon_activitystate_stale_case = *real;
}
