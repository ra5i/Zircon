// ZirconSystemCompat — iOS 17/18 Objective-C and C APIs for iOS 16.
// Classes are compiled under private source names and given Apple's runtime
// name with objc_runtime_name, so the app's _OBJC_CLASS_$_<Name> imports bind
// to them. Methods added to existing system classes are added only when the
// running OS does not already implement them.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <os/log.h>
#import <os/lock.h>

#define ZR_CLASS(name) __attribute__((objc_runtime_name(#name), visibility("default")))
#define ZR_EXPORT __attribute__((visibility("default")))

os_log_t zr_log(void);
// Logs once per distinct message: used when a fallback with reduced behaviour runs.
void zr_note_once(NSString *message);
// Adds `imp` as `sel` on `cls` only if instances of `cls` do not respond to it.
BOOL zr_add_if_missing(Class cls, SEL sel, IMP imp, const char *types);
BOOL zr_add_class_if_missing(Class cls, SEL sel, IMP imp, const char *types);

// Base for compat classes: absorbs selectors this library does not implement
// (returns zero/nil, logs once) instead of raising, matching messaging nil.
@interface ZRCompatObject : NSObject
@end
