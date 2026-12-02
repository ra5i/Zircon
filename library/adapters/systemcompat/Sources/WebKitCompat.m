// WKWebsiteDataStore identifiers (iOS 17) on iOS 16.
//
// iOS 16 has one persistent website data store per app. The first identifier
// the app asks for (remembered across launches) is given the default,
// persistent store, so a single-profile app keeps its cookies and storage.
// Any other identifier gets its own non-persistent store for the life of the
// process, so profiles never share website data; data of additional profiles
// does not survive a relaunch on iOS 16.
#import <WebKit/WebKit.h>
#import "ZRCompat.h"

static NSString *const kZRPrimaryStoreKey = @"org.zircon.compat.WKPrimaryDataStoreIdentifier";
static const void *kZRStoreIdentifier = &kZRStoreIdentifier;

static NSMutableDictionary<NSString *, WKWebsiteDataStore *> *zr_stores(void) {
    static NSMutableDictionary *d; static dispatch_once_t once;
    dispatch_once(&once, ^{ d = [NSMutableDictionary new]; });
    return d;
}

static WKWebsiteDataStore *zr_dataStoreForIdentifier(id self, SEL _cmd, NSUUID *identifier) {
    if (!identifier) return [WKWebsiteDataStore defaultDataStore];
    NSString *key = identifier.UUIDString;
    @synchronized (zr_stores()) {
        WKWebsiteDataStore *s = zr_stores()[key];
        if (s) return s;
        NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
        NSString *primary = [ud stringForKey:kZRPrimaryStoreKey];
        if (!primary) { primary = key; [ud setObject:key forKey:kZRPrimaryStoreKey]; }
        if ([primary isEqualToString:key]) {
            s = [WKWebsiteDataStore defaultDataStore];
        } else {
            s = [WKWebsiteDataStore nonPersistentDataStore];
            zr_note_once(@"WKWebsiteDataStore: additional profiles use non-persistent stores on iOS 16");
        }
        objc_setAssociatedObject(s, kZRStoreIdentifier, identifier, OBJC_ASSOCIATION_COPY_NONATOMIC);
        zr_stores()[key] = s;
        return s;
    }
}

static NSUUID *zr_storeIdentifier(WKWebsiteDataStore *self, SEL _cmd) {
    return objc_getAssociatedObject(self, kZRStoreIdentifier);
}

static void zr_removeDataStoreForIdentifier(id self, SEL _cmd, NSUUID *identifier, void (^completion)(NSError *)) {
    NSString *key = identifier.UUIDString;
    WKWebsiteDataStore *s;
    @synchronized (zr_stores()) { s = zr_stores()[key]; [zr_stores() removeObjectForKey:key]; }
    NSString *primary = [NSUserDefaults.standardUserDefaults stringForKey:kZRPrimaryStoreKey];
    if (key && [key isEqualToString:primary]) {
        // The primary profile's data lives in the default store: clear it.
        [NSUserDefaults.standardUserDefaults removeObjectForKey:kZRPrimaryStoreKey];
        [[WKWebsiteDataStore defaultDataStore] removeDataOfTypes:[WKWebsiteDataStore allWebsiteDataTypes]
                                                   modifiedSince:[NSDate distantPast]
                                               completionHandler:^{ if (completion) completion(nil); }];
        return;
    }
    (void)s;   // non-persistent: released with the last reference
    dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(nil); });
}

static void zr_fetchAllDataStoreIdentifiers(id self, SEL _cmd, void (^completion)(NSArray<NSUUID *> *)) {
    NSMutableArray *ids = [NSMutableArray new];
    @synchronized (zr_stores()) {
        for (NSString *k in zr_stores()) { NSUUID *u = [[NSUUID alloc] initWithUUIDString:k]; if (u) [ids addObject:u]; }
    }
    NSString *primary = [NSUserDefaults.standardUserDefaults stringForKey:kZRPrimaryStoreKey];
    NSUUID *p = primary ? [[NSUUID alloc] initWithUUIDString:primary] : nil;
    if (p && ![ids containsObject:p]) [ids addObject:p];
    dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(ids); });
}

// Proxy configurations need iOS 17 networking; ignored (no proxy).
static void zr_setProxyConfigurations(id self, SEL _cmd, NSArray *configs) {
    if (configs.count) zr_note_once(@"WKWebsiteDataStore proxyConfigurations are not available on iOS 16; ignored");
}
static void zr_setInspectable(WKWebView *self, SEL _cmd, BOOL inspectable) {}   // iOS 16.4+: Web Inspector
static BOOL zr_isInspectable(WKWebView *self, SEL _cmd) { return NO; }

__attribute__((constructor)) static void zr_install_webkit(void) {
    @autoreleasepool {
        Class ds = [WKWebsiteDataStore class];
        zr_add_class_if_missing(ds, @selector(dataStoreForIdentifier:), (IMP)zr_dataStoreForIdentifier, "@@:@");
        zr_add_class_if_missing(ds, @selector(removeDataStoreForIdentifier:completionHandler:), (IMP)zr_removeDataStoreForIdentifier, "v@:@@?");
        zr_add_class_if_missing(ds, @selector(fetchAllDataStoreIdentifiers:), (IMP)zr_fetchAllDataStoreIdentifiers, "v@:@?");
        zr_add_if_missing(ds, @selector(identifier), (IMP)zr_storeIdentifier, "@@:");
        zr_add_if_missing(ds, @selector(setProxyConfigurations:), (IMP)zr_setProxyConfigurations, "v@:@");
        zr_add_if_missing([WKWebView class], @selector(setInspectable:), (IMP)zr_setInspectable, "v@:B");
        zr_add_if_missing([WKWebView class], @selector(isInspectable), (IMP)zr_isInspectable, "B@:");
    }
}
