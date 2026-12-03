// Public iOS 17/18 methods on classes that exist on iOS 16 (see
// APIDefaultsTable.inc). Plain properties are kept per object, so a value an
// app sets reads back; they have no effect on iOS 16 behaviour. Getters of
// never-set properties return the documented default when one is listed
// below, otherwise zero / nil / NO. Methods with real iOS 16 equivalents are
// implemented individually at the end of this file.
#import <UIKit/UIKit.h>
#import <PhotosUI/PhotosUI.h>
#import <CoreSpotlight/CoreSpotlight.h>
#import <CoreML/CoreML.h>
#import <AVFAudio/AVFAudio.h>
#import "ZRCompat.h"

enum { ZR_GET, ZR_SET };
typedef struct { const char *cls; char side; const char *sel; const char *types; int kind; } ZREntry;
static const ZREntry kEntries[] = {
#include "APIDefaultsTable.inc"
};

static const void *kZRBag = &kZRBag;
static NSMutableDictionary *zr_bag(id self, BOOL create) {
    NSMutableDictionary *d = objc_getAssociatedObject(self, kZRBag);
    if (!d && create) { d = [NSMutableDictionary new]; objc_setAssociatedObject(self, kZRBag, d, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    return d;
}
static NSString *zr_getter_key(SEL s) {
    NSString *n = NSStringFromSelector(s);
    if (n.length > 2 && [n hasPrefix:@"is"] && isupper([n characterAtIndex:2]))
        n = [[[n substringWithRange:NSMakeRange(2, 1)] lowercaseString] stringByAppendingString:[n substringFromIndex:3]];
    return n;
}
static NSString *zr_setter_key(SEL s) {
    NSString *n = NSStringFromSelector(s);
    n = [n substringWithRange:NSMakeRange(3, n.length - 4)];
    return [[[n substringToIndex:1] lowercaseString] stringByAppendingString:[n substringFromIndex:1]];
}
static id zr_stored(id self, SEL s) { return zr_bag(self, NO)[zr_getter_key(s)]; }
static void zr_store(id self, SEL s, id v) {
    NSMutableDictionary *d = zr_bag(self, YES);
    if (v) d[zr_setter_key(s)] = v; else [d removeObjectForKey:zr_setter_key(s)];
}

// Defaults that are not zero.
static NSDictionary *zr_defaults(void) {
    static NSDictionary *d; static dispatch_once_t once;
    dispatch_once(&once, ^{ d = @{
        @"alpha": @1.0,                                                         // UIListContentConfiguration
        @"maximumSize": [NSValue valueWithCGSize:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)], // UIWindowSceneGeometry
        @"transform": [NSValue valueWithCGAffineTransform:CGAffineTransformIdentity],   // UITextSelectionRect
    }; });
    return d;
}
static id zr_value(id self, SEL s) { return zr_stored(self, s) ?: zr_defaults()[zr_getter_key(s)]; }

static id g_obj(id self, SEL s) { return zr_stored(self, s); }
static long g_long(id self, SEL s) { return [zr_value(self, s) longValue]; }
static double g_double(id self, SEL s) { return [zr_value(self, s) doubleValue]; }
static CGSize g_size(id self, SEL s) { NSValue *v = zr_value(self, s); return v ? v.CGSizeValue : CGSizeZero; }
static CGRect g_rect(id self, SEL s) { NSValue *v = zr_value(self, s); return v ? v.CGRectValue : CGRectZero; }
static NSDirectionalEdgeInsets g_insets(id self, SEL s) { NSValue *v = zr_value(self, s); return v ? v.directionalEdgeInsetsValue : NSDirectionalEdgeInsetsZero; }
static CGAffineTransform g_transform(id self, SEL s) { NSValue *v = zr_value(self, s); return v ? v.CGAffineTransformValue : CGAffineTransformIdentity; }

static void s_obj(id self, SEL s, id v) { zr_store(self, s, [v conformsToProtocol:@protocol(NSCopying)] && ![v isKindOfClass:[NSMutableArray class]] ? [v copy] : v); }
static void s_long(id self, SEL s, long v) { zr_store(self, s, @(v)); }
static void s_bool(id self, SEL s, BOOL v) { zr_store(self, s, @(v)); }
static void s_double(id self, SEL s, double v) { zr_store(self, s, @(v)); }
static void s_rect(id self, SEL s, CGRect v) { zr_store(self, s, [NSValue valueWithCGRect:v]); }
static void s_insets(id self, SEL s, NSDirectionalEdgeInsets v) { zr_store(self, s, [NSValue valueWithDirectionalEdgeInsets:v]); }

static IMP zr_imp_for(const ZREntry *e) {
    const char *t = e->types;
    if (e->kind == ZR_GET) {
        if (t[0] == '@') return (IMP)g_obj;
        if (strchr("qQBcCiIlLsS", t[0])) return (IMP)g_long;
        if (t[0] == 'd') return (IMP)g_double;
        if (!strncmp(t, "{CGSize", 7)) return (IMP)g_size;
        if (!strncmp(t, "{CGRect", 7)) return (IMP)g_rect;
        if (!strncmp(t, "{NSDirectionalEdgeInsets", 24)) return (IMP)g_insets;
        if (!strncmp(t, "{CGAffineTransform", 18)) return (IMP)g_transform;
    } else {
        const char *a = strstr(t, ":") + 1;           // after "v24@0:"
        while (*a >= '0' && *a <= '9') a++;     // skip the frame offset
        if (a[0] == '@') return (IMP)s_obj;            // objects and blocks ("@?")
        if (a[0] == 'B') return (IMP)s_bool;
        if (strchr("qQcCiIlLsS", a[0])) return (IMP)s_long;
        if (a[0] == 'd') return (IMP)s_double;
        if (!strncmp(a, "{CGRect", 7)) return (IMP)s_rect;
        if (!strncmp(a, "{NSDirectionalEdgeInsets", 24)) return (IMP)s_insets;
    }
    return NULL;
}

#pragma mark - Methods with iOS 16 equivalents

static void zr_performPrimaryAction(UIControl *self, SEL _cmd) {
    [self sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
}
static id zr_listCellConfiguration(id self, SEL _cmd) {          // iOS 18 name of listPlainCellConfiguration
    return [UIBackgroundConfiguration listPlainCellConfiguration];
}
static NSString *zr_regionCode(NSLocale *self, SEL _cmd) { return [self objectForKey:NSLocaleCountryCode]; }
static id zr_pencilInitWithDelegate(UIPencilInteraction *self, SEL _cmd, id delegate) {
    if ((self = [self init])) self.delegate = delegate;
    return self;
}
static void zr_cancelByProducingResumeData(NSURLSessionUploadTask *self, SEL _cmd, void (^completion)(NSData *)) {
    [self cancel];                                              // iOS 16 uploads cannot be resumed
    if (completion) completion(nil);
}
static void zr_barItemSetSymbolImage(UIBarButtonItem *self, SEL _cmd, UIImage *image, id transition) { self.image = image; }
static void zr_setTabBarHiddenPlain(UITabBarController *self, SEL _cmd, BOOL hidden) { self.tabBar.hidden = hidden; }
static void zr_noop(id self, SEL _cmd) {}
static BOOL zr_yes(id self, SEL _cmd) { return YES; }
static id zr_nil(id self, SEL _cmd) { return nil; }

__attribute__((constructor)) static void zr_install_api_defaults(void) {
    @autoreleasepool {
        for (size_t i = 0; i < sizeof kEntries / sizeof *kEntries; i++) {
            const ZREntry *e = &kEntries[i];
            Class c = objc_getClass(e->cls);
            IMP imp = zr_imp_for(e);
            if (!c || !imp) continue;
            SEL s = sel_registerName(e->sel);
            if (e->side == '+') zr_add_class_if_missing(c, s, imp, e->types);
            else zr_add_if_missing(c, s, imp, e->types);
        }
        zr_add_if_missing([UIControl class], @selector(performPrimaryAction), (IMP)zr_performPrimaryAction, "v@:");
        zr_add_class_if_missing([UIBackgroundConfiguration class], @selector(listCellConfiguration), (IMP)zr_listCellConfiguration, "@@:");
        zr_add_if_missing([NSLocale class], @selector(regionCode), (IMP)zr_regionCode, "@@:");
        zr_add_if_missing([UIPencilInteraction class], @selector(initWithDelegate:), (IMP)zr_pencilInitWithDelegate, "@@:@");
        zr_add_if_missing([NSURLSessionUploadTask class], @selector(cancelByProducingResumeData:), (IMP)zr_cancelByProducingResumeData, "v@:@?");
        zr_add_if_missing([UIBarButtonItem class], @selector(setSymbolImage:withContentTransition:), (IMP)zr_barItemSetSymbolImage, "v@:@@");
        zr_add_if_missing([UITabBarController class], @selector(setTabBarHidden:), (IMP)zr_setTabBarHiddenPlain, "v@:B");
        zr_add_if_missing([AVAudioFile class], @selector(close), (IMP)zr_noop, "v@:");          // closed on release
        zr_add_if_missing([AVAudioFile class], @selector(isOpen), (IMP)zr_yes, "B@:");
        zr_add_if_missing([PHPickerViewController class], @selector(zoomIn), (IMP)zr_noop, "v@:");
        zr_add_if_missing([PHPickerViewController class], @selector(zoomOut), (IMP)zr_noop, "v@:");
        zr_add_class_if_missing([CSUserQuery class], @selector(prepare), (IMP)zr_noop, "v@:");
        zr_add_if_missing([MLModel class], @selector(newState), (IMP)zr_nil, "@@:");          // stateful models: iOS 18
    }
}
