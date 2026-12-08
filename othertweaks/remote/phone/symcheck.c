// zircon-rc-symcheck: report which capture/input/encoder symbols the running iOS resolves, and
// from which image. Diagnostic only: it calls nothing it looks up.
#include <dlfcn.h>
#include <stdio.h>

static const char *libs[] = {
    "/System/Library/Frameworks/IOSurface.framework/IOSurface",
    "/System/Library/Frameworks/QuartzCore.framework/QuartzCore",
    "/System/Library/Frameworks/IOKit.framework/IOKit",
    "/System/Library/Frameworks/VideoToolbox.framework/VideoToolbox",
    "/System/Library/Frameworks/CoreVideo.framework/CoreVideo",
    "/System/Library/PrivateFrameworks/IOMobileFramebuffer.framework/IOMobileFramebuffer",
    "/System/Library/PrivateFrameworks/BackBoardServices.framework/BackBoardServices",
    "/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices",
};

static const char *syms[] = {
    "CARenderServerRenderDisplay", "CARenderServerRenderDisplayExcludeList", "CARenderServerGetPort",
    "CARenderServerCaptureDisplay", "CARenderServerRenderClientSurface",
    "IOSurfaceCreate", "IOSurfaceLock", "IOSurfaceUnlock", "IOSurfaceGetBaseAddress", "IOSurfaceGetBytesPerRow",
    "IOMobileFramebufferGetMainDisplay", "IOMobileFramebufferGetLayerDefaultSurface",
    "IOMobileFramebufferCopyLayerDisplayedSurface", "IOMobileFramebufferGetDisplaySize",
    "IOHIDEventCreateDigitizerEvent", "IOHIDEventCreateDigitizerFingerEvent", "IOHIDEventAppendEvent",
    "IOHIDEventSetIntegerValue", "IOHIDEventSetSenderID", "IOHIDEventCreateKeyboardEvent",
    "IOHIDEventSystemClientCreate", "IOHIDEventSystemClientDispatchEvent",
    "BKSHIDEventSetDigitizerInfo", "BKSHIDEventSendToFocusedProcess",
    "VTCompressionSessionCreate", "VTSessionSetProperty", "VTCompressionSessionEncodeFrame",
    "CVPixelBufferCreateWithIOSurface",
};

int main(void) {
    for (unsigned i = 0; i < sizeof libs / sizeof *libs; i++)
        printf("lib %s %s\n", dlopen(libs[i], RTLD_LAZY) ? "loaded" : "MISSING", libs[i]);
    for (unsigned i = 0; i < sizeof syms / sizeof *syms; i++) {
        void *p = dlsym(RTLD_DEFAULT, syms[i]);
        Dl_info info = {0};
        if (p && dladdr(p, &info))
            printf("sym %-45s found  %s\n", syms[i], info.dli_fname);
        else
            printf("sym %-45s MISSING\n", syms[i]);
    }
    return 0;
}
