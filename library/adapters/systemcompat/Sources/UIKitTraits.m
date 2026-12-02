// iOS 17 trait-change registration, traitOverrides and trait classes on iOS 16.
//
// Registration: registerForTraitChanges:withAction: / withHandler: /
// withTarget:action: and unregisterForTraitChanges: are added to UIView,
// UIViewController and UIPresentationController (and UIWindowScene, where
// registrations are kept but never fire: iOS 16 has no scene trait callback).
// They fire from traitCollectionDidChange:, which this library wraps on those
// classes, when one of the registered traits differs from the previous
// collection. Subclasses that override traitCollectionDidChange: without
// calling super do not deliver registrations (iOS 17 does).
#import <UIKit/UIKit.h>
#import "ZRCompat.h"

#pragma mark - Trait classes

// Each trait class answers the UITraitCollection key it stands for
// (nil when iOS 16 has no such trait: it then never changes).
@interface ZRTraitBase : ZRCompatObject
+ (NSString *)zr_key;
@end
@implementation ZRTraitBase
+ (NSString *)zr_key { return nil; }
+ (NSString *)identifier { return NSStringFromClass(self); }
+ (NSString *)name { return NSStringFromClass(self); }
+ (BOOL)affectsColorAppearance { return NO; }
@end

#define ZR_TRAIT(Name, key) \
    ZR_CLASS(Name) @interface ZR##Name : ZRTraitBase @end \
    @implementation ZR##Name + (NSString *)zr_key { return key; } @end

ZR_TRAIT(UITraitUserInterfaceIdiom, @"userInterfaceIdiom")
ZR_TRAIT(UITraitUserInterfaceStyle, @"userInterfaceStyle")
ZR_TRAIT(UITraitLayoutDirection, @"layoutDirection")
ZR_TRAIT(UITraitDisplayScale, @"displayScale")
ZR_TRAIT(UITraitHorizontalSizeClass, @"horizontalSizeClass")
ZR_TRAIT(UITraitVerticalSizeClass, @"verticalSizeClass")
ZR_TRAIT(UITraitForceTouchCapability, @"forceTouchCapability")
ZR_TRAIT(UITraitPreferredContentSizeCategory, @"preferredContentSizeCategory")
ZR_TRAIT(UITraitDisplayGamut, @"displayGamut")
ZR_TRAIT(UITraitAccessibilityContrast, @"accessibilityContrast")
ZR_TRAIT(UITraitUserInterfaceLevel, @"userInterfaceLevel")
ZR_TRAIT(UITraitLegibilityWeight, @"legibilityWeight")
ZR_TRAIT(UITraitActiveAppearance, @"activeAppearance")
ZR_TRAIT(UITraitToolbarItemPresentationSize, @"toolbarItemPresentationSize")
ZR_TRAIT(UITraitImageDynamicRange, @"imageDynamicRange")
ZR_TRAIT(UITraitTypesettingLanguage, @"typesettingLanguage")
ZR_TRAIT(UITraitSceneCaptureState, @"sceneCaptureState")
ZR_TRAIT(UITraitListEnvironment, @"listEnvironment")

static NSString *zr_trait_key(id trait) {
    if (!object_isClass(trait)) return nil;
    if ([trait respondsToSelector:@selector(zr_key)]) {
        NSString *k = [trait zr_key];
        return (k && [UITraitCollection instancesRespondToSelector:NSSelectorFromString(k)]) ? k : nil;
    }
    return nil;
}

// Value of a trait in a collection, for change detection. Custom (app-defined)
// traits are read from the collection's custom-trait storage.
static const void *kZRCustomTraits = &kZRCustomTraits;
static id zr_trait_value(UITraitCollection *tc, id trait) {
    NSDictionary *custom = objc_getAssociatedObject(tc, kZRCustomTraits);
    if ([trait isKindOfClass:[NSString class]]) return custom[trait];     // Swift trait identifier
    NSString *k = zr_trait_key(trait);
    if (k) return [tc valueForKey:k];
    return custom[NSStringFromClass(trait)];
}

#pragma mark - Registrations

@interface ZRTraitRegistration : NSObject
@property (nonatomic, copy) NSArray *traits;
@property (nonatomic, weak) id target;
@property (nonatomic) SEL action;
@property (nonatomic) BOOL targetIsEnvironment;
@property (nonatomic, copy) void (^handler)(id env, UITraitCollection *previous);
@end
@implementation ZRTraitRegistration @end

static const void *kZRRegistrations = &kZRRegistrations;

static NSMutableArray *zr_regs(id env, BOOL create) {
    NSMutableArray *a = objc_getAssociatedObject(env, kZRRegistrations);
    if (!a && create) { a = [NSMutableArray new]; objc_setAssociatedObject(env, kZRRegistrations, a, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    return a;
}

static id zr_register(id env, NSArray *traits, ZRTraitRegistration *r) {
    r.traits = traits ?: @[];
    [zr_regs(env, YES) addObject:r];
    if ([env isKindOfClass:[UIWindowScene class]])
        zr_note_once(@"registerForTraitChanges on UIWindowScene is stored but never fires on iOS 16");
    return r;
}

static id zr_regAction(id self, SEL _cmd, NSArray *traits, SEL action) {
    ZRTraitRegistration *r = [ZRTraitRegistration new];
    r.target = self; r.action = action; r.targetIsEnvironment = YES;
    return zr_register(self, traits, r);
}
static id zr_regTarget(id self, SEL _cmd, NSArray *traits, id target, SEL action) {
    ZRTraitRegistration *r = [ZRTraitRegistration new];
    r.target = target; r.action = action;
    return zr_register(self, traits, r);
}
static id zr_regHandler(id self, SEL _cmd, NSArray *traits, id handler) {
    ZRTraitRegistration *r = [ZRTraitRegistration new];
    r.handler = handler;
    return zr_register(self, traits, r);
}
static void zr_unregister(id self, SEL _cmd, id registration) {
    [zr_regs(self, NO) removeObjectIdenticalTo:registration];
}

static void zr_fire(id env, UITraitCollection *previous) {
    NSArray *regs = [zr_regs(env, NO) copy];
    if (!regs.count || !previous) return;
    UITraitCollection *current = [env traitCollection];
    for (ZRTraitRegistration *r in regs) {
        BOOL changed = NO;
        for (id t in r.traits) {
            id a = zr_trait_value(previous, t), b = zr_trait_value(current, t);
            if (a != b && ![a isEqual:b]) { changed = YES; break; }
        }
        if (!changed) continue;
        if (r.handler) { r.handler(env, previous); continue; }
        id target = r.targetIsEnvironment ? env : r.target;
        if (!target || !r.action) continue;
        NSMethodSignature *sig = [target methodSignatureForSelector:r.action];
        NSUInteger n = sig ? sig.numberOfArguments : 2;
        if (n <= 2) ((void (*)(id, SEL))objc_msgSend)(target, r.action);
        else if (n == 3) ((void (*)(id, SEL, id))objc_msgSend)(target, r.action, env);
        else ((void (*)(id, SEL, id, id))objc_msgSend)(target, r.action, env, previous);
    }
}

// Wrap traitCollectionDidChange: on a base class.
static void zr_wrap_trait_did_change(Class cls) {
    SEL sel = @selector(traitCollectionDidChange:);
    Method m = class_getInstanceMethod(cls, sel);
    __block IMP orig = m ? method_getImplementation(m) : NULL;
    IMP mine = imp_implementationWithBlock(^(id self, UITraitCollection *previous) {
        if (orig) ((void (*)(id, SEL, id))orig)(self, sel, previous);
        zr_fire(self, previous);
    });
    unsigned count = 0; BOOL own = NO;
    Method *list = class_copyMethodList(cls, &count);
    for (unsigned i = 0; i < count; i++) if (method_getName(list[i]) == sel) { own = YES; break; }
    free(list);
    if (own) method_setImplementation(m, mine);
    else class_addMethod(cls, sel, mine, "v@:@");
}

#pragma mark - Mutable traits (traitOverrides, traitCollectionByModifyingTraits:)

// Stores trait values set through the UIMutableTraits protocol. Known traits
// become a UITraitCollection; for traitOverrides the result is applied to the
// owner the way iOS 16 allows: overrideUserInterfaceStyle on views and view
// controllers, and the parent's setOverrideTraitCollection:forChildViewController:
// for view controllers. Other overrides are kept and logged once.
@interface ZRMutableTraits : ZRCompatObject
@property (nonatomic, weak) id owner;
@property (nonatomic, strong) NSMutableDictionary<NSString *, id> *values;   // key -> value
@property (nonatomic, strong) NSMutableDictionary<NSString *, id> *custom;   // class name -> object
- (UITraitCollection *)collection;
@end

static NSString *zr_key_for_selector(SEL sel, BOOL *isSetter) {
    NSString *s = NSStringFromSelector(sel);
    if ([s hasPrefix:@"set"] && [s hasSuffix:@":"] && [s componentsSeparatedByString:@":"].count == 2) {
        *isSetter = YES;
        NSString *k = [s substringWithRange:NSMakeRange(3, s.length - 4)];
        return [[[k substringToIndex:1] lowercaseString] stringByAppendingString:[k substringFromIndex:1]];
    }
    *isSetter = NO;
    return [s containsString:@":"] ? nil : s;
}

static UITraitCollection *zr_collection_for(NSString *k, id v) {
    NSInteger i = [v integerValue];
    if ([k isEqual:@"horizontalSizeClass"]) return [UITraitCollection traitCollectionWithHorizontalSizeClass:i];
    if ([k isEqual:@"verticalSizeClass"]) return [UITraitCollection traitCollectionWithVerticalSizeClass:i];
    if ([k isEqual:@"userInterfaceStyle"]) return [UITraitCollection traitCollectionWithUserInterfaceStyle:i];
    if ([k isEqual:@"userInterfaceIdiom"]) return [UITraitCollection traitCollectionWithUserInterfaceIdiom:i];
    if ([k isEqual:@"layoutDirection"]) return [UITraitCollection traitCollectionWithLayoutDirection:i];
    if ([k isEqual:@"forceTouchCapability"]) return [UITraitCollection traitCollectionWithForceTouchCapability:i];
    if ([k isEqual:@"displayGamut"]) return [UITraitCollection traitCollectionWithDisplayGamut:i];
    if ([k isEqual:@"accessibilityContrast"]) return [UITraitCollection traitCollectionWithAccessibilityContrast:i];
    if ([k isEqual:@"userInterfaceLevel"]) return [UITraitCollection traitCollectionWithUserInterfaceLevel:i];
    if ([k isEqual:@"legibilityWeight"]) return [UITraitCollection traitCollectionWithLegibilityWeight:i];
    if ([k isEqual:@"activeAppearance"]) return [UITraitCollection traitCollectionWithActiveAppearance:i];
    if ([k isEqual:@"displayScale"]) return [UITraitCollection traitCollectionWithDisplayScale:[v doubleValue]];
    if ([k isEqual:@"preferredContentSizeCategory"] && [v isKindOfClass:[NSString class]])
        return [UITraitCollection traitCollectionWithPreferredContentSizeCategory:v];
    return nil;
}

@implementation ZRMutableTraits
- (instancetype)init {
    if ((self = [super init])) { _values = [NSMutableDictionary new]; _custom = [NSMutableDictionary new]; }
    return self;
}
- (UITraitCollection *)collection {
    NSMutableArray *parts = [NSMutableArray new];
    [self.values enumerateKeysAndObjectsUsingBlock:^(NSString *k, id v, BOOL *stop) {
        UITraitCollection *tc = zr_collection_for(k, v);
        if (tc) [parts addObject:tc];
        else zr_note_once([NSString stringWithFormat:@"trait %@ is not supported on iOS 16; ignored", k]);
    }];
    return [UITraitCollection traitCollectionWithTraitsFromCollections:parts];
}
- (void)apply {
    id owner = self.owner;
    if (!owner) return;
    NSNumber *style = self.values[@"userInterfaceStyle"];
    if ([owner respondsToSelector:@selector(setOverrideUserInterfaceStyle:)])
        [owner setOverrideUserInterfaceStyle:style ? style.integerValue : UIUserInterfaceStyleUnspecified];
    if ([owner isKindOfClass:[UIViewController class]]) {
        UIViewController *vc = owner, *parent = vc.parentViewController;
        if (parent) [parent setOverrideTraitCollection:(self.values.count ? [self collection] : nil) forChildViewController:vc];
        else if (self.values.count > (style ? 1 : 0))
            zr_note_once(@"traitOverrides on a view controller without a parent: only userInterfaceStyle applies on iOS 16");
    } else if ([owner isKindOfClass:[UIView class]] && self.values.count > (style ? 1 : 0)) {
        zr_note_once(@"traitOverrides on UIView: only userInterfaceStyle applies on iOS 16");
    }
}
- (void)setObject:(id)object forTrait:(Class)trait {
    if (object) self.custom[NSStringFromClass(trait)] = object; else [self.custom removeObjectForKey:NSStringFromClass(trait)];
}
- (id)objectForTrait:(Class)trait {
    id v = self.custom[NSStringFromClass(trait)];
    if (v) return v;
    return [trait respondsToSelector:@selector(defaultValue)] ? [trait performSelector:@selector(defaultValue)] : nil;
}
- (BOOL)containsTrait:(id)trait {
    NSString *k = zr_trait_key(trait);
    return k ? self.values[k] != nil : self.custom[NSStringFromClass(trait)] != nil;
}
- (void)removeTrait:(id)trait {
    NSString *k = zr_trait_key(trait);
    if (k) [self.values removeObjectForKey:k]; else [self.custom removeObjectForKey:NSStringFromClass(trait)];
    [self apply];
}
- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    NSMethodSignature *s = [super methodSignatureForSelector:sel];
    if (s) return s;
    struct objc_method_description d = protocol_getMethodDescription(@protocol(UIMutableTraits), sel, YES, YES);
    if (!d.types) d = protocol_getMethodDescription(@protocol(UIMutableTraits), sel, NO, YES);
    return d.types ? [NSMethodSignature signatureWithObjCTypes:d.types] : [super methodSignatureForSelector:sel];
}
- (void)forwardInvocation:(NSInvocation *)inv {
    BOOL setter = NO;
    NSString *key = zr_key_for_selector(inv.selector, &setter);
    NSMethodSignature *sig = inv.methodSignature;
    if (!key) { [super forwardInvocation:inv]; return; }
    if (setter) {
        const char *t = [sig getArgumentTypeAtIndex:2];
        id v = nil;
        if (t[0] == '@') { __unsafe_unretained id o; [inv getArgument:&o atIndex:2]; v = o; }
        else if (t[0] == 'd') { double d; [inv getArgument:&d atIndex:2]; v = @(d); }
        else if (t[0] == 'f') { float f; [inv getArgument:&f atIndex:2]; v = @(f); }
        else { NSInteger i = 0; [inv getArgument:&i atIndex:2]; v = @(i); }
        if (v) self.values[key] = v; else [self.values removeObjectForKey:key];
        [self apply];
        return;
    }
    id v = self.values[key];
    if (!v && [self.owner respondsToSelector:@selector(traitCollection)]) {
        UITraitCollection *tc = [self.owner traitCollection];
        if ([tc respondsToSelector:NSSelectorFromString(key)]) v = [tc valueForKey:key];
    }
    const char *r = sig.methodReturnType;
    if (r[0] == '@') { __unsafe_unretained id o = v; [inv setReturnValue:&o]; }
    else if (r[0] == 'd') { double d = [v doubleValue]; [inv setReturnValue:&d]; }
    else if (r[0] == 'f') { float f = [v floatValue]; [inv setReturnValue:&f]; }
    else if (sig.methodReturnLength <= sizeof(NSInteger)) { NSInteger i = [v integerValue]; [inv setReturnValue:&i]; }
}
@end

static const void *kZROverrides = &kZROverrides;
static id zr_traitOverrides(id self, SEL _cmd) {
    ZRMutableTraits *t = objc_getAssociatedObject(self, kZROverrides);
    if (!t) { t = [ZRMutableTraits new]; t.owner = self; objc_setAssociatedObject(self, kZROverrides, t, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    return t;
}
static void zr_updateTraitsIfNeeded(id self, SEL _cmd) {
    // iOS 16 updates traits during layout.
    if ([self isKindOfClass:[UIView class]]) [(UIView *)self layoutIfNeeded];
    else if ([self isKindOfClass:[UIViewController class]] && [(UIViewController *)self isViewLoaded]) [[(UIViewController *)self view] layoutIfNeeded];
}

static UITraitCollection *zr_tc_with_custom(UITraitCollection *tc, NSDictionary *custom) {
    if (custom.count) {
        NSMutableDictionary *merged = [objc_getAssociatedObject(tc, kZRCustomTraits) mutableCopy] ?: [NSMutableDictionary new];
        [merged addEntriesFromDictionary:custom];
        objc_setAssociatedObject(tc, kZRCustomTraits, merged, OBJC_ASSOCIATION_COPY_NONATOMIC);
    }
    return tc;
}
static id zr_tcByModifying(UITraitCollection *self, SEL _cmd, void (^block)(id)) {
    ZRMutableTraits *m = [ZRMutableTraits new];
    if (block) block(m);
    UITraitCollection *tc = [UITraitCollection traitCollectionWithTraitsFromCollections:@[self, [m collection]]];
    NSMutableDictionary *custom = [objc_getAssociatedObject(self, kZRCustomTraits) mutableCopy] ?: [NSMutableDictionary new];
    [custom addEntriesFromDictionary:m.custom];
    return zr_tc_with_custom(tc, custom);
}
static id zr_tcWithTraits(Class self, SEL _cmd, void (^block)(id)) {
    return zr_tcByModifying([UITraitCollection traitCollectionWithTraitsFromCollections:@[]], _cmd, block);
}
static id zr_tcObjectForTrait(UITraitCollection *self, SEL _cmd, Class trait) {
    id v = [objc_getAssociatedObject(self, kZRCustomTraits) objectForKey:NSStringFromClass(trait)];
    if (v) return v;
    return [trait respondsToSelector:@selector(defaultValue)] ? [trait performSelector:@selector(defaultValue)] : nil;
}

#pragma mark - Hooks for ZirconSwiftAPICompat (Swift UITraitDefinition support)

// Custom trait values of a collection, keyed by trait identifier.
ZR_EXPORT NSDictionary *zircon_trait_custom_values(UITraitCollection *tc) {
    return objc_getAssociatedObject(tc, kZRCustomTraits) ?: @{};
}
// A collection with `values` (builtin trait key -> NSNumber/NSString) applied on
// top of `base`, carrying `custom` (identifier -> value) merged over base's.
ZR_EXPORT UITraitCollection *zircon_trait_collection(UITraitCollection *base, NSDictionary *values, NSDictionary *custom) {
    ZRMutableTraits *m = [ZRMutableTraits new];
    [m.values addEntriesFromDictionary:values ?: @{}];
    UITraitCollection *tc = [UITraitCollection traitCollectionWithTraitsFromCollections:base ? @[base, [m collection]] : @[[m collection]]];
    NSMutableDictionary *merged = [zircon_trait_custom_values(base) mutableCopy];
    [merged addEntriesFromDictionary:custom ?: @{}];
    return merged.count ? zr_tc_with_custom(tc, merged) : tc;
}
// traitOverrides object of an environment (UIView / UIViewController / ...).
ZR_EXPORT id zircon_trait_overrides(id env) { return zr_traitOverrides(env, @selector(traitOverrides)); }
// Set / remove a builtin (key) or custom (identifier) value on a traitOverrides object.
ZR_EXPORT void zircon_trait_overrides_set(id overrides, NSString *key, BOOL custom, id value) {
    ZRMutableTraits *m = overrides;
    NSMutableDictionary *d = custom ? m.custom : m.values;
    if (value) d[key] = value; else [d removeObjectForKey:key];
    [m apply];
}
ZR_EXPORT id zircon_trait_overrides_get(id overrides, NSString *key, BOOL custom) {
    ZRMutableTraits *m = overrides;
    return (custom ? m.custom : m.values)[key];
}
// Register a handler for a mixed list of trait classes / Swift trait identifiers.
ZR_EXPORT id zircon_register_trait_handler(id env, NSArray *traits, void (^handler)(id env, UITraitCollection *previous)) {
    ZRTraitRegistration *r = [ZRTraitRegistration new];
    r.handler = handler;
    return zr_register(env, traits, r);
}
ZR_EXPORT id zircon_register_trait_target(id env, NSArray *traits, id target, SEL action) {
    ZRTraitRegistration *r = [ZRTraitRegistration new];
    if (target) r.target = target; else r.targetIsEnvironment = YES;
    r.action = action;
    return zr_register(env, traits, r);
}

__attribute__((constructor)) static void zr_install_traits(void) {
    @autoreleasepool {
        Class envs[] = { [UIView class], [UIViewController class], [UIPresentationController class], [UIWindowScene class] };
        for (size_t i = 0; i < sizeof envs / sizeof *envs; i++) {
            Class c = envs[i];
            if ([c instancesRespondToSelector:@selector(registerForTraitChanges:withHandler:)]) return; // iOS 17+
            zr_add_if_missing(c, @selector(registerForTraitChanges:withAction:), (IMP)zr_regAction, "@@:@:");
            zr_add_if_missing(c, @selector(registerForTraitChanges:withTarget:action:), (IMP)zr_regTarget, "@@:@@:");
            zr_add_if_missing(c, @selector(registerForTraitChanges:withHandler:), (IMP)zr_regHandler, "@@:@@?");
            zr_add_if_missing(c, @selector(unregisterForTraitChanges:), (IMP)zr_unregister, "v@:@");
            zr_add_if_missing(c, @selector(traitOverrides), (IMP)zr_traitOverrides, "@@:");
            zr_add_if_missing(c, @selector(updateTraitsIfNeeded), (IMP)zr_updateTraitsIfNeeded, "v@:");
            if (c != [UIWindowScene class]) zr_wrap_trait_did_change(c);
        }
        Class tc = [UITraitCollection class];
        zr_add_if_missing(tc, @selector(traitCollectionByModifyingTraits:), (IMP)zr_tcByModifying, "@@:@?");
        zr_add_class_if_missing(tc, @selector(traitCollectionWithTraits:), (IMP)zr_tcWithTraits, "@@:@?");
        zr_add_if_missing(tc, @selector(objectForTrait:), (IMP)zr_tcObjectForTrait, "@@:#");
    }
}
