#import "ZRCompat.h"

os_log_t zr_log(void) {
    static os_log_t log; static dispatch_once_t once;
    dispatch_once(&once, ^{ log = os_log_create("org.zircon.compat", "system"); });
    return log;
}

void zr_note_once(NSString *message) {
    static NSMutableSet *seen; static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
    os_unfair_lock_lock(&lock);
    if (!seen) seen = [NSMutableSet new];
    BOOL first = ![seen containsObject:message];
    if (first) [seen addObject:message];
    os_unfair_lock_unlock(&lock);
    if (first) os_log(zr_log(), "ZIRCON compat: %{public}@", message);
}

BOOL zr_add_if_missing(Class cls, SEL sel, IMP imp, const char *types) {
    if (!cls || [cls instancesRespondToSelector:sel]) return NO;
    return class_addMethod(cls, sel, imp, types);
}

BOOL zr_add_class_if_missing(Class cls, SEL sel, IMP imp, const char *types) {
    if (!cls || [cls respondsToSelector:sel]) return NO;
    return class_addMethod(object_getClass(cls), sel, imp, types);
}

static NSMethodSignature *zr_absorb_signature(SEL sel) {
    // Pointer-sized return (set to 0) and pointer-sized arguments that are
    // never read: the caller sees nil / 0 / NO, as when messaging nil.
    NSUInteger n = 0;
    for (const char *s = sel_getName(sel); *s; s++) if (*s == ':') n++;
    NSMutableString *t = [NSMutableString stringWithString:@"^v@:"];
    for (NSUInteger i = 0; i < n; i++) [t appendString:@"^v"];
    return [NSMethodSignature signatureWithObjCTypes:t.UTF8String];
}

static void zr_absorb(NSInvocation *inv, id target) {
    zr_note_once([NSString stringWithFormat:@"unimplemented %c[%@ %@] returned 0",
                  object_isClass(target) ? '+' : '-',
                  NSStringFromClass(object_isClass(target) ? target : [target class]),
                  NSStringFromSelector(inv.selector)]);
    void *zero = NULL;
    [inv setReturnValue:&zero];
}

@implementation ZRCompatObject
- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    return [super methodSignatureForSelector:sel] ?: zr_absorb_signature(sel);
}
- (void)forwardInvocation:(NSInvocation *)inv { zr_absorb(inv, self); }
+ (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    return [super methodSignatureForSelector:sel] ?: zr_absorb_signature(sel);
}
+ (void)forwardInvocation:(NSInvocation *)inv { zr_absorb(inv, self); }
@end
