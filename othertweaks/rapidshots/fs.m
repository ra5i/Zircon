#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <fcntl.h>
#include <unistd.h>

static NSString *const dom = @"com.ra5i.rapidshots";
static BOOL on_ = YES;
static double gap_ = 0;
static IMP o_ges;

static void load(void)
{
    CFPreferencesAppSynchronize((__bridge CFStringRef)dom);
    id e = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("enabled"), (__bridge CFStringRef)dom));
    id g = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("gap"), (__bridge CFStringRef)dom));
    on_ = e ? [e boolValue] : YES;
    gap_ = g ? [g doubleValue] : 0;
    if (gap_ < 0) gap_ = 0;
    if (gap_ > 400) gap_ = 400;
#ifdef DBG
    { char b[80]; int n = snprintf(b, sizeof b, "on=%d gap=%.0f e=%s\n", on_, gap_, [[e description] UTF8String] ?: "nil"); int f = open("/var/tmp/fs-log.txt", O_WRONLY | O_CREAT | O_APPEND, 0644); write(f, b, n); close(f); }
#endif
}

static void hear(CFNotificationCenterRef c, void *o, CFStringRef n, const void *x, CFDictionaryRef i)
{
    load();
}

static void n_ges(id self, SEL s, id g)
{
    ((void (*)(id, SEL, id))o_ges)(self, s, g);
    if (!on_ || !g) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(gap_ * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
        if ([g respondsToSelector:@selector(_resetGestureRecognizer)]) [g performSelector:@selector(_resetGestureRecognizer)];
    });
}

__attribute__((constructor)) static void go(void)
{
    if (![[[NSBundle mainBundle] bundleIdentifier] isEqualToString:@"com.apple.springboard"]) return;
    Class c = objc_getClass("SBCombinationHardwareButton");
    Method m = c ? class_getInstanceMethod(c, sel_registerName("screenshotGesture:")) : NULL;
    if (!m) return;
    load();
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, hear, CFSTR("com.ra5i.rapidshots/prefs"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    o_ges = method_setImplementation(m, (IMP)n_ges);
}
