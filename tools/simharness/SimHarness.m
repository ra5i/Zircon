// ZIRCON simulator test harness (TEST ONLY: never packaged into an app).
//
// An ad-hoc-signed app in the iOS Simulator cannot carry restricted
// entitlements, so app-group containers and the keychain are unavailable to
// it, while on a device (TrollStore keeps the app's entitlements) they work.
// Loaded with SIMCTL_CHILD_DYLD_INSERT_LIBRARIES, this stands in for both:
//  * -[NSFileManager containerURLForSecurityApplicationGroupIdentifier:]
//    returns <app data>/Library/ZirconSimHarness/Groups/<id> when the system
//    returns nil;
//  * SecItemAdd / CopyMatching / Update / Delete fall back to a store kept in
//    <app data>/Library/ZirconSimHarness/keychain.plist when the system
//    answers errSecMissingEntitlement.
#import <Foundation/Foundation.h>
#import <Security/Security.h>
#import <objc/runtime.h>

static NSURL *zh_root(void) {
    NSURL *lib = [[NSFileManager.defaultManager URLsForDirectory:NSLibraryDirectory inDomains:NSUserDomainMask] firstObject];
    NSURL *u = [lib URLByAppendingPathComponent:@"ZirconSimHarness" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:u withIntermediateDirectories:YES attributes:nil error:nil];
    return u;
}

#pragma mark - App groups

static IMP zh_origContainer;
static NSURL *zh_container(id self, SEL _cmd, NSString *group) {
    NSURL *u = ((NSURL *(*)(id, SEL, NSString *))zh_origContainer)(self, _cmd, group);
    if (u || !group) return u;
    u = [[zh_root() URLByAppendingPathComponent:@"Groups" isDirectory:YES] URLByAppendingPathComponent:group isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:u withIntermediateDirectories:YES attributes:nil error:nil];
    return u;
}

#pragma mark - Keychain

static NSString *zh_default_group(void) {
    NSString *g = NSProcessInfo.processInfo.environment[@"ZIRCON_SIM_ACCESS_GROUP"];
    return g ?: [@"SIMHARNESS." stringByAppendingString:NSBundle.mainBundle.bundleIdentifier ?: @"app"];
}
static NSURL *zh_kc_url(void) { return [zh_root() URLByAppendingPathComponent:@"keychain.plist"]; }
static NSMutableArray<NSMutableDictionary *> *zh_items(void) {
    static NSMutableArray *items; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray *saved = [NSKeyedUnarchiver unarchivedObjectOfClasses:[NSSet setWithObjects:NSArray.class, NSDictionary.class, NSMutableDictionary.class, NSString.class, NSData.class, NSNumber.class, NSDate.class, nil]
                                                             fromData:[NSData dataWithContentsOfURL:zh_kc_url()] ?: [NSData data] error:nil];
        items = [NSMutableArray new];
        for (NSDictionary *d in saved) [items addObject:[d mutableCopy]];
    });
    return items;
}
static void zh_save(void) {
    NSData *d = [NSKeyedArchiver archivedDataWithRootObject:zh_items() requiringSecureCoding:YES error:nil];
    [d writeToURL:zh_kc_url() atomically:YES];
}
static NSLock *zh_lock(void) { static NSLock *l; static dispatch_once_t o; dispatch_once(&o, ^{ l = [NSLock new]; }); return l; }

// Attributes used to match items: everything in the query except control keys.
static BOOL zh_is_control_key(NSString *k) {
    static NSSet *ctl; static dispatch_once_t o;
    dispatch_once(&o, ^{ ctl = [NSSet setWithObjects:(__bridge id)kSecReturnData, (__bridge id)kSecReturnAttributes,
        (__bridge id)kSecReturnRef, (__bridge id)kSecReturnPersistentRef, (__bridge id)kSecMatchLimit, (__bridge id)kSecValueData,
        (__bridge id)kSecUseDataProtectionKeychain, (__bridge id)kSecAttrSynchronizable, (__bridge id)kSecUseAuthenticationContext,
        (__bridge id)kSecAttrAccessControl, (__bridge id)kSecUseAuthenticationUI, nil]; });
    return [ctl containsObject:k];
}
static BOOL zh_matches(NSDictionary *item, NSDictionary *query) {
    for (NSString *k in query) {
        if (zh_is_control_key(k)) continue;
        id want = query[k], have = item[k];
        if ([k isEqual:(__bridge id)kSecAttrAccessGroup] && !have) have = zh_default_group();
        if ([k isEqual:(__bridge id)kSecAttrAccessible] && !have) have = (__bridge id)kSecAttrAccessibleWhenUnlocked;
        if (![want isEqual:have]) return NO;
    }
    return YES;
}
static id zh_result(NSDictionary *item, NSDictionary *query) {
    BOOL data = [query[(__bridge id)kSecReturnData] boolValue], attrs = [query[(__bridge id)kSecReturnAttributes] boolValue];
    if (attrs) {
        NSMutableDictionary *r = [NSMutableDictionary new];
        for (NSString *k in item) if (![k isEqual:(__bridge id)kSecValueData]) r[k] = item[k];
        if (!r[(__bridge id)kSecAttrAccessGroup]) r[(__bridge id)kSecAttrAccessGroup] = zh_default_group();
        if (!r[(__bridge id)kSecAttrAccessible]) r[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleWhenUnlocked;
        if (data && item[(__bridge id)kSecValueData]) r[(__bridge id)kSecValueData] = item[(__bridge id)kSecValueData];
        return r;
    }
    if (data) return item[(__bridge id)kSecValueData] ?: [NSData data];
    return nil;
}

static OSStatus zh_add(NSDictionary *q, CFTypeRef *result) {
    [zh_lock() lock];
    NSMutableDictionary *probe = [NSMutableDictionary new];
    for (NSString *k in @[(__bridge id)kSecClass, (__bridge id)kSecAttrService, (__bridge id)kSecAttrAccount,
                          (__bridge id)kSecAttrAccessGroup, (__bridge id)kSecAttrApplicationTag, (__bridge id)kSecAttrLabel])
        if (q[k]) probe[k] = q[k];
    for (NSDictionary *i in zh_items()) if (zh_matches(i, probe)) { [zh_lock() unlock]; return errSecDuplicateItem; }
    NSMutableDictionary *item = [NSMutableDictionary new];
    for (NSString *k in q) {
        if (zh_is_control_key(k) && ![k isEqual:(__bridge id)kSecValueData]) continue;
        id v = q[k];
        if ([v isKindOfClass:NSString.class] || [v isKindOfClass:NSData.class] || [v isKindOfClass:NSNumber.class] || [v isKindOfClass:NSDate.class]) item[k] = v;
    }
    if (!item[(__bridge id)kSecAttrAccessGroup]) item[(__bridge id)kSecAttrAccessGroup] = zh_default_group();
    if (!item[(__bridge id)kSecAttrAccessible]) item[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleWhenUnlocked;
    [zh_items() addObject:item];
    zh_save();
    if (result) *result = (__bridge_retained CFTypeRef)zh_result(item, q);
    [zh_lock() unlock];
    return errSecSuccess;
}
static OSStatus zh_copy(NSDictionary *q, CFTypeRef *result) {
    [zh_lock() lock];
    BOOL all = [q[(__bridge id)kSecMatchLimit] isEqual:(__bridge id)kSecMatchLimitAll];
    NSMutableArray *out = [NSMutableArray new];
    for (NSDictionary *i in zh_items()) if (zh_matches(i, q)) { id r = zh_result(i, q); if (r) [out addObject:r]; else [out addObject:@{}]; if (!all) break; }
    [zh_lock() unlock];
    if (!out.count) return errSecItemNotFound;
    if (result) *result = (__bridge_retained CFTypeRef)(all ? out : out[0]);
    return errSecSuccess;
}
static OSStatus zh_update(NSDictionary *q, NSDictionary *changes) {
    [zh_lock() lock];
    NSUInteger n = 0;
    for (NSMutableDictionary *i in zh_items()) if (zh_matches(i, q)) { [i addEntriesFromDictionary:changes]; n++; }
    if (n) zh_save();
    [zh_lock() unlock];
    return n ? errSecSuccess : errSecItemNotFound;
}
static OSStatus zh_delete(NSDictionary *q) {
    [zh_lock() lock];
    NSIndexSet *idx = [zh_items() indexesOfObjectsPassingTest:^BOOL(NSDictionary *i, NSUInteger n, BOOL *s) { return zh_matches(i, q); }];
    [zh_items() removeObjectsAtIndexes:idx];
    if (idx.count) zh_save();
    [zh_lock() unlock];
    return idx.count ? errSecSuccess : errSecItemNotFound;
}

static OSStatus my_SecItemAdd(CFDictionaryRef q, CFTypeRef *r) {
    OSStatus s = SecItemAdd(q, r);
    return s == errSecMissingEntitlement ? zh_add((__bridge NSDictionary *)q, r) : s;
}
static OSStatus my_SecItemCopyMatching(CFDictionaryRef q, CFTypeRef *r) {
    OSStatus s = SecItemCopyMatching(q, r);
    return s == errSecMissingEntitlement ? zh_copy((__bridge NSDictionary *)q, r) : s;
}
static OSStatus my_SecItemUpdate(CFDictionaryRef q, CFDictionaryRef a) {
    OSStatus s = SecItemUpdate(q, a);
    return s == errSecMissingEntitlement ? zh_update((__bridge NSDictionary *)q, (__bridge NSDictionary *)a) : s;
}
static OSStatus my_SecItemDelete(CFDictionaryRef q) {
    OSStatus s = SecItemDelete(q);
    return s == errSecMissingEntitlement ? zh_delete((__bridge NSDictionary *)q) : s;
}

// The Simulator's host kernel can report a socket-address length larger than
// the caller's buffer from getsockname/getpeername (seen with CFStream sockets
// on macOS 26); a device kernel never does. Clamp it, as POSIX specifies.
#include <sys/socket.h>
static int my_getsockname(int fd, struct sockaddr *a, socklen_t *len) {
    socklen_t cap = len ? *len : 0;
    int r = getsockname(fd, a, len);
    if (getenv("ZIRCON_SIM_TRACE_SOCK")) NSLog(@"ZIRCON harness getsockname fd=%d r=%d cap=%u len=%u fam=%d", fd, r, cap, len ? *len : 0, a ? a->sa_family : -1);
    if (r == 0 && len && *len > cap) *len = cap;
    return r;
}
static int my_getpeername(int fd, struct sockaddr *a, socklen_t *len) {
    socklen_t cap = len ? *len : 0;
    int r = getpeername(fd, a, len);
    if (r == 0 && len && *len > cap) *len = cap;
    return r;
}

__attribute__((used, section("__DATA,__interpose"))) static const struct { const void *replacement, *original; } zh_interpose[] = {
    { (const void *)my_SecItemAdd, (const void *)SecItemAdd },
    { (const void *)my_SecItemCopyMatching, (const void *)SecItemCopyMatching },
    { (const void *)my_SecItemUpdate, (const void *)SecItemUpdate },
    { (const void *)my_SecItemDelete, (const void *)SecItemDelete },
    { (const void *)my_getsockname, (const void *)getsockname },
    { (const void *)my_getpeername, (const void *)getpeername },
};

__attribute__((constructor)) static void zh_init(void) {
    Method m = class_getInstanceMethod(NSFileManager.class, @selector(containerURLForSecurityApplicationGroupIdentifier:));
    zh_origContainer = method_setImplementation(m, (IMP)zh_container);
    NSLog(@"ZIRCON sim harness loaded (test only)");
}
