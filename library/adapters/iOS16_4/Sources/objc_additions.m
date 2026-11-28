// ZirconiOS164Compat — Objective-C methods new in iOS 16.4 that Instagram 457
// calls once its 16.4 gates pass. Each method is ADDED only if the class does
// not already implement it (so on iOS >= 16.4 nothing changes).
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <ctype.h>
#import <MediaAccessibility/MediaAccessibility.h>

// MADimFlashingLightsEnabled (iOS 16.4): the setting does not exist on 16.1 -> false.
__attribute__((visibility("default"))) Boolean zircon_MADimFlashingLightsEnabled(void) { return false; }

static const void *kZirconStore = &kZirconStore;

static NSMutableDictionary *store(id self) {
    NSMutableDictionary *d = objc_getAssociatedObject(self, kZirconStore);
    if (!d) { d = [NSMutableDictionary new]; objc_setAssociatedObject(self, kZirconStore, d, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    return d;
}

// Stored BOOL / NSInteger properties without system effect on 16.1.
// One canonical key per property: "setFoo:" / "isFoo" / "foo" -> "foo".
static NSString *key(SEL sel) {
    NSString *s = NSStringFromSelector(sel);
    if ([s hasPrefix:@"set"] && [s hasSuffix:@":"]) s = [s substringWithRange:NSMakeRange(3, s.length - 4)];
    else if ([s hasPrefix:@"is"] && s.length > 2 && isupper([s characterAtIndex:2])) s = [s substringFromIndex:2];
    return [[[s substringToIndex:1] lowercaseString] stringByAppendingString:[s substringFromIndex:1]];
}
static BOOL getBool(id self, SEL _cmd) { return [store(self)[key(_cmd)] boolValue]; }
static NSInteger getInt(id self, SEL _cmd) { return [store(self)[key(_cmd)] integerValue]; }
static void setBool(id self, SEL _cmd, BOOL v) { store(self)[key(_cmd)] = @(v); }
static void setInt(id self, SEL _cmd, NSInteger v) { store(self)[key(_cmd)] = @(v); }
static id getNil(id self, SEL _cmd) { return nil; }

static void add(const char *cls, const char *sel, IMP imp, const char *types) {
    Class c = objc_getClass(cls);
    if (!c) return;                                            // class absent: callers get nil
    SEL s = sel_registerName(sel);
    if (class_respondsToSelector(c, s)) return;                // real implementation exists
    class_addMethod(c, s, imp, types);
}

__attribute__((constructor)) static void zircon_ios164_objc(void) {
    // WKWebView.inspectable (iOS 16.4). Getter is isInspectable.
    add("WKWebView", "isInspectable", (IMP)getBool, "B@:");
    add("WKWebView", "inspectable", (IMP)getBool, "B@:");
    add("WKWebView", "setInspectable:", (IMP)setBool, "v@:B");
    // MTLCompileOptions (iOS 16.4): stored only; dynamic-library symbol options have no 16.1 meaning.
    add("MTLCompileOptions", "allowReferencingUndefinedSymbols", (IMP)getBool, "B@:");
    add("MTLCompileOptions", "setAllowReferencingUndefinedSymbols:", (IMP)setBool, "v@:B");
    add("MTLCompileOptions", "compileSymbolVisibility", (IMP)getInt, "q@:");
    add("MTLCompileOptions", "setCompileSymbolVisibility:", (IMP)setInt, "v@:q");
    // MetricKit crash diagnostics: newer exception-reason accessors -> nil on old payloads.
    add("MXCrashDiagnostic", "exceptionReason", (IMP)getNil, "@@:");
}
