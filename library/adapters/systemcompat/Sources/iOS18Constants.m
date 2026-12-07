// Constants added after iOS 16.1 that apps reference directly (first seen in Gemini 1.2026).
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdint.h>

#define ZR_EXPORT __attribute__((visibility("default")))

// "enum case" value for PHPickerConfiguration.Selection.continuous (iOS 17). The iOS 16
// picker has no continuous mode, so the case carries the .default tag (the picker's
// normal tap-to-select behaviour), copied from the system at load time. 0 is the
// .default tag in the 16.1.2 overlay's declaration order (default, ordered, people).
ZR_EXPORT int32_t zircon_phpicker_selection_continuous __asm__("_$s8PhotosUI21PHPickerConfigurationV9SelectionO10continuousyA2EmFWC") = 0;

__attribute__((constructor)) static void zircon_init_phpicker_case(void) {
    const char *libs[] = {"/usr/lib/swift/libswiftPhotosUI.dylib",
                          "/System/Library/Frameworks/PhotosUI.framework/PhotosUI"};
    for (unsigned i = 0; i < 2; i++) {
        void *h = dlopen(libs[i], RTLD_NOLOAD | RTLD_LAZY);
        if (!h) continue;
        const int32_t *def = (const int32_t *)dlsym(h, "$s8PhotosUI21PHPickerConfigurationV9SelectionO7defaultyA2EmFWC");
        if (def) { zircon_phpicker_selection_continuous = *def; return; }
    }
}
