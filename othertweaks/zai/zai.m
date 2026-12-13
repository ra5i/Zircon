#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <QuartzCore/QuartzCore.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/stat.h>
#include <mach-o/dyld.h>
#include <dirent.h>
#include <pthread.h>
#include <notify.h>
#include <dlfcn.h>
#include <unistd.h>
#include <fcntl.h>

static NSString *const dom = @"com.ra5i.zai";
#define SOCK "/var/tmp/zai.sock"
#define NMAX 3000

static char mb[1100];
static char base[1100];
static BOOL inapp;
static __thread int deep;

static NSDictionary *conf(void)
{
    return [NSDictionary dictionaryWithContentsOfFile:[NSString stringWithFormat:@"%s/var/mobile/Library/Preferences/com.ra5i.zai.plist", base]];
}

static NSArray *allowed(void)
{
    NSDictionary *d = conf();
    NSString *s = [d[@"apps"] isKindOfClass:[NSString class]] ? d[@"apps"] : @"";
    {
        CFPreferencesAppSynchronize((__bridge CFStringRef)dom);
        id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("apps"), (__bridge CFStringRef)dom));
        if ([v isKindOfClass:[NSString class]]) s = v;
    }
    NSMutableArray *a = [NSMutableArray array];
    for (NSString *p in [s componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@", \n"]])
        if (p.length && ![p isEqual:@"com.apple.springboard"]) [a addObject:p];
    return a;
}

static BOOL on_(void)
{
    if (inapp) {
        char m[1200];
        snprintf(m, sizeof m, "%s.on", mb);
        return access(m, F_OK) == 0;
    }
    CFPreferencesAppSynchronize((__bridge CFStringRef)dom);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("on"), (__bridge CFStringRef)dom));
    if (!v) v = CFBridgingRelease(CFPreferencesCopyValue(CFSTR("on"), (__bridge CFStringRef)dom, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
    if (!v) v = [[[NSUserDefaults alloc] initWithSuiteName:dom] objectForKey:@"on"];
    return [v boolValue];
}

static NSString *str(NSDictionary *q, NSString *k)
{
    id v = q[k];
    return [v isKindOfClass:[NSString class]] ? v : @"";
}

static int num(NSDictionary *q, NSString *k)
{
    id v = q[k];
    return [v isKindOfClass:[NSNumber class]] || [v isKindOfClass:[NSString class]] ? [v intValue] : 0;
}

static id call(id o, const char *s)
{
    SEL k = sel_registerName(s);
    if (!o || ![o respondsToSelector:k]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(o, k);
}

static BOOL flag(id o, const char *s)
{
    SEL k = sel_registerName(s);
    if (!o || ![o respondsToSelector:k]) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(o, k);
}

static id onmain(id (^b)(void))
{
    if ([NSThread isMainThread]) return b();
    __block id r = nil;
    dispatch_semaphore_t s = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_main_queue(), ^{
        r = b();
        dispatch_semaphore_signal(s);
    });
    if (dispatch_semaphore_wait(s, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC))) return @{@"err": @"main thread busy"};
    return r;
}

static NSString *cut(NSString *t, NSUInteger n)
{
    if ([t isKindOfClass:[NSAttributedString class]]) t = ((NSAttributedString *)t).string;
    if (![t isKindOfClass:[NSString class]]) return @"";
    return t.length > n ? [t substringToIndex:[t rangeOfComposedCharacterSequenceAtIndex:n].location] : t;
}

static NSDictionary *dumpv(UIView *v, int d, int *n, int maxd)
{
    if (++*n > NMAX) return nil;
    NSMutableDictionary *o = [NSMutableDictionary dictionary];
    o[@"c"] = NSStringFromClass([v class]);
    o[@"f"] = NSStringFromCGRect(v.frame);
    if (v.hidden) o[@"hidden"] = @YES;
    if (v.alpha < 1) o[@"a"] = @(v.alpha);
    NSString *t = nil;
    if ([v isKindOfClass:[UILabel class]]) t = ((UILabel *)v).text;
    else if ([v isKindOfClass:[UIButton class]]) t = [(UIButton *)v titleForState:UIControlStateNormal];
    else if ([v isKindOfClass:[UITextField class]]) t = ((UITextField *)v).secureTextEntry ? @"[secure]" : ((UITextField *)v).text;
    else if ([v isKindOfClass:[UITextView class]]) t = ((UITextView *)v).secureTextEntry ? @"[secure]" : ((UITextView *)v).text;
    if (t.length) o[@"text"] = cut(t, 200);
    NSString *al = cut(v.accessibilityLabel, 120);
    if (al.length) o[@"label"] = al;
    NSString *ai = cut(v.accessibilityIdentifier, 120);
    if (ai.length) o[@"id"] = ai;
    id r = v.nextResponder;
    if ([r isKindOfClass:[UIViewController class]]) o[@"vc"] = NSStringFromClass([r class]);
    BOOL secure = ([v isKindOfClass:[UITextField class]] || [v isKindOfClass:[UITextView class]]) && [(id<UITextInputTraits>)v isSecureTextEntry];
    if (!secure && d < maxd && v.subviews.count) {
        NSMutableArray *k = [NSMutableArray array];
        for (UIView *s in v.subviews) {
            NSDictionary *x = dumpv(s, d + 1, n, maxd);
            if (x) [k addObject:x];
        }
        if (k.count) o[@"k"] = k;
    }
    return o;
}

static NSDictionary *tree(NSDictionary *q)
{
    int maxd = MIN(MAX(num(q, @"depth") ?: 30, 1), 60);
    return onmain(^id {
        NSMutableArray *ws = [NSMutableArray array];
        NSMutableArray *all = [NSMutableArray array];
        for (UIWindow *w in UIApplication.sharedApplication.windows) [all addObject:w];
        for (UIScene *sc in UIApplication.sharedApplication.connectedScenes)
            if ([sc isKindOfClass:[UIWindowScene class]])
                for (UIWindow *w in ((UIWindowScene *)sc).windows) if (![all containsObject:w]) [all addObject:w];
        int n = 0;
        for (UIWindow *w in all) {
            NSDictionary *x = dumpv(w, 0, &n, maxd);
            if (!x) break;
            NSMutableDictionary *m = [x mutableCopy];
            m[@"level"] = @(w.windowLevel);
            if (w.isKeyWindow) m[@"key"] = @YES;
            [ws addObject:m];
        }
        return @{@"process": NSBundle.mainBundle.bundleIdentifier ?: @"?", @"nodes": @(n), @"capped": @(n > NMAX), @"windows": ws};
    });
}

static NSDictionary *sys(void)
{
    return onmain(^id {
        NSMutableDictionary *o = [NSMutableDictionary dictionary];
        UIDevice *d = UIDevice.currentDevice;
        o[@"ios"] = d.systemVersion;
        o[@"model"] = d.model;
        id fa = call(UIApplication.sharedApplication, "_accessibilityFrontMostApplication");
        id bid = call(fa, "bundleIdentifier");
        o[@"front"] = bid ?: @"SpringBoard (home or lock screen)";
        id lm = call((id)objc_getClass("SBLockScreenManager"), "sharedInstance");
        if (lm) o[@"locked"] = @(flag(lm, "isUILocked"));
        d.batteryMonitoringEnabled = YES;
        o[@"battery"] = @(d.batteryLevel);
        NSMutableArray *im = [NSMutableArray array];
        for (uint32_t i = 0; i < _dyld_image_count(); i++) {
            const char *p = _dyld_get_image_name(i);
            const char *q = p ? strstr(p, "TweakInject/") : NULL;
            if (q) [im addObject:[@(q + 12) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]];
        }
        o[@"tweaks"] = im;
        return o;
    });
}

static NSArray *meths(Class c)
{
    unsigned n = 0;
    Method *m = class_copyMethodList(c, &n);
    NSMutableArray *a = [NSMutableArray array];
    for (unsigned i = 0; i < n; i++) [a addObject:@(sel_getName(method_getName(m[i])))];
    free(m);
    return a;
}

static NSDictionary *klass(NSDictionary *q)
{
    NSString *nm = str(q, @"name"), *fd = str(q, @"find");
    if (nm.length) {
        Class c = NSClassFromString(nm);
        if (!c) return @{@"err": @"no such class"};
        NSMutableArray *chain = [NSMutableArray array];
        for (Class s = class_getSuperclass(c); s; s = class_getSuperclass(s)) [chain addObject:NSStringFromClass(s)];
        return @{@"class": nm, @"super": chain, @"instance": meths(c), @"classm": meths(object_getClass(c))};
    }
    if (!fd.length) return @{@"err": @"give name or find"};
    NSString *pre = q[@"prefix"] ? str(q, @"prefix") : (inapp ? @"" : @"SB");
    BOOL sel = [str(q, @"in") isEqual:@"sel"];
    NSMutableArray *hit = [NSMutableArray array];
    unsigned n = 0;
    Class *cs = objc_copyClassList(&n);
    for (unsigned i = 0; i < n && hit.count < 200; i++) {
        const char *cn = class_getName(cs[i]);
        if (pre.length && strncmp(cn, pre.UTF8String, pre.length)) continue;
        if (!sel) {
            if (strcasestr(cn, fd.UTF8String)) [hit addObject:@(cn)];
            continue;
        }
        @autoreleasepool {
            for (NSString *m in meths(cs[i]))
                if ([m rangeOfString:fd options:NSCaseInsensitiveSearch].location != NSNotFound && hit.count < 200) [hit addObject:[NSString stringWithFormat:@"%s %@", cn, m]];
        }
    }
    free(cs);
    return @{@"hits": hit, @"capped": @(hit.count >= 200)};
}

#define CRASH "/var/mobile/Library/Logs/CrashReporter"

static NSDictionary *crashes(NSDictionary *q)
{
    NSString *nm = str(q, @"name");
    if (nm.length) {
        if ([nm containsString:@"/"] || [nm hasPrefix:@"."]) return @{@"err": @"bad name"};
        NSData *d = [NSData dataWithContentsOfFile:[@CRASH "/" stringByAppendingString:nm]];
        if (!d) return @{@"err": @"cannot read"};
        if (d.length > 300000) d = [d subdataWithRange:NSMakeRange(0, 300000)];
        NSString *tx = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: [[NSString alloc] initWithData:d encoding:NSISOLatin1StringEncoding];
        return @{@"name": nm, @"text": tx ?: @""};
    }
    NSMutableArray *l = [NSMutableArray array];
    DIR *dp = opendir(CRASH);
    if (!dp) return @{@"err": @"cannot open the crash folder"};
    struct dirent *e;
    while ((e = readdir(dp))) {
        if (e->d_name[0] == '.') continue;
        char p[1024];
        snprintf(p, sizeof p, CRASH "/%s", e->d_name);
        struct stat st;
        if (stat(p, &st) || S_ISDIR(st.st_mode)) continue;
        [l addObject:@{@"name": @(e->d_name), @"t": @((long)st.st_mtime), @"size": @((long)st.st_size)}];
    }
    closedir(dp);
    [l sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [b[@"t"] compare:a[@"t"]]; }];
    if (l.count > 40) [l removeObjectsInRange:NSMakeRange(40, l.count - 40)];
    return @{@"files": l};
}

static NSMutableArray *calls;
static NSMutableDictionary *hooks;
static NSRecursiveLock *lk;

static void unhook(NSString *key)
{
    [lk lock];
    NSArray *h = hooks[key];
    if (h) {
        method_setImplementation((Method)[h[0] pointerValue], (IMP)[h[1] pointerValue]);
        ((NSMutableData *)h[2]).length = 0;
    }
    [hooks removeObjectForKey:key];
    [lk unlock];
}

static BOOL plain(const char *t)
{
    while (*t && strchr("rnNoORV", *t)) t++;
    return *t && strchr("@#:qQiIsSlLcCB^*v", *t);
}

static NSString *seen(const char *t, uintptr_t v)
{
    while (*t && strchr("rnNoORV", *t)) t++;
    if (*t == '#') return v ? NSStringFromClass((__bridge Class)(void *)v) : @"nil";
    if (*t == '@') return v ? NSStringFromClass(object_getClass((__bridge __unsafe_unretained id)(void *)v)) : @"nil";
    if (*t == ':') return v ? @(sel_getName((SEL)v)) : @"nil";
    if (*t == 'B' || *t == 'c') return [NSString stringWithFormat:@"%d", (int)(signed char)v];
    if (strchr("iIsSC", *t)) return [NSString stringWithFormat:@"%d", (int)v];
    if (strchr("qQlL", *t)) return [NSString stringWithFormat:@"%lld", (long long)v];
    return @"ptr";
}

typedef uintptr_t (*Fn)(void *, SEL, uintptr_t, uintptr_t, uintptr_t, uintptr_t, uintptr_t, uintptr_t);

static NSDictionary *trace(NSDictionary *q)
{
    NSString *cn = str(q, @"class"), *sn = str(q, @"sel");
    Class c = cn.length ? NSClassFromString(cn) : nil;
    if (!c || !sn.length) return @{@"err": @"give a class and a selector that exist"};
    if (num(q, @"static")) c = object_getClass(c);
    SEL sel = NSSelectorFromString(sn);
    Method m = class_getInstanceMethod(c, sel);
    if (!m) return @{@"err": @"no such method"};
    if ([@[@"retain", @"release", @"autorelease", @"dealloc", @"retainCount", @"_tryRetain", @"_isDeallocating", @"retainWeakReference", @"allowsWeakReference", @".cxx_destruct", @"class", @"alloc", @"init"] containsObject:sn] || [sn hasPrefix:@"init"] || [sn hasPrefix:@"new"] || [sn hasPrefix:@"copy"])
        return @{@"err": @"this method cannot be traced safely"};
    unsigned n = method_getNumberOfArguments(m);
    NSMutableArray *types = [NSMutableArray array];
    char buf[64];
    method_getReturnType(m, buf, sizeof buf);
    BOOL ok = n <= 8 && plain(buf);
    for (unsigned i = 2; ok && i < n; i++) {
        method_getArgumentType(m, i, buf, sizeof buf);
        ok = plain(buf);
        [types addObject:@(buf)];
    }
    if (!ok) return @{@"err": @"only objects and integers, up to six arguments, can be traced"};
    NSString *key = [NSString stringWithFormat:@"%@ %@", NSStringFromClass(c), sn];
    if (class_isMetaClass(c)) key = [@"+" stringByAppendingString:key];
    unhook(key);
    class_addMethod(c, sel, method_getImplementation(m), method_getTypeEncoding(m));
    m = class_getInstanceMethod(c, sel);
    IMP orig = method_getImplementation(m);
    NSMutableData *live = [NSMutableData dataWithLength:1];
    IMP mine = imp_implementationWithBlock(^uintptr_t(void *me, uintptr_t a, uintptr_t b, uintptr_t c2, uintptr_t d, uintptr_t e, uintptr_t f) {
        if (!deep && live.length) {
            deep = 1;
            uintptr_t v[6] = {a, b, c2, d, e, f};
            NSMutableArray *args = [NSMutableArray array];
            for (NSUInteger i = 0; i < types.count; i++) [args addObject:seen([types[i] UTF8String], v[i])];
            [lk lock];
            [calls addObject:@{@"t": @(CACurrentMediaTime()), @"call": key, @"args": args, @"main": @((BOOL)[NSThread isMainThread])}];
            if (calls.count > 300) [calls removeObjectAtIndex:0];
            [lk unlock];
            deep = 0;
        }
        return ((Fn)orig)(me, sel, a, b, c2, d, e, f);
    });
    [lk lock];
    method_setImplementation(m, mine);
    hooks[key] = @[[NSValue valueWithPointer:m], [NSValue valueWithPointer:(void *)orig], live];
    [lk unlock];
    int secs = num(q, @"seconds") ?: 60;
    secs = MIN(MAX(secs, 1), 300);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, secs * NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ if (live.length) unhook(key); });
    return @{@"tracing": key, @"seconds": @(secs)};
}

static NSDictionary *traced(NSDictionary *q)
{
    [lk lock];
    if (num(q, @"stop"))
        for (NSString *k in [hooks.allKeys copy]) unhook(k);
    NSDictionary *r = @{@"calls": [calls copy], @"active": [hooks.allKeys copy]};
    [calls removeAllObjects];
    [lk unlock];
    return r;
}

static NSDictionary *relay(NSString *app, NSDictionary *q)
{
    if (![allowed() containsObject:app]) return @{@"err": @"that app is not in the list under Zircon MCP in Settings"};
    id p = [(id)objc_getClass("LSApplicationProxy") respondsToSelector:sel_registerName("applicationProxyForIdentifier:")]
        ? ((id (*)(id, SEL, id))objc_msgSend)((id)objc_getClass("LSApplicationProxy"), sel_registerName("applicationProxyForIdentifier:"), app) : nil;
    NSURL *u = call(p, "dataContainerURL");
    if (!u) return @{@"err": @"no data folder for that app"};
    NSString *m = [u.path stringByAppendingPathComponent:@"tmp/zai"];
    NSString *rq = [m stringByAppendingString:@".req"], *rs = [m stringByAppendingString:@".res"];
    NSString *mark = [m stringByAppendingString:@".on"];
    if (access(mark.UTF8String, F_OK)) {
        if (![NSData.data writeToFile:mark atomically:NO]) return @{@"err": @"cannot reach that app"};
        chmod(mark.UTF8String, 0666);
        return @{@"err": @"ready now. Close the app on the iPhone, open it again, then repeat"};
    }
    NSMutableDictionary *w = [q mutableCopy];
    [w removeObjectForKey:@"app"];
    unlink(rs.UTF8String);
    if (![[NSJSONSerialization dataWithJSONObject:w options:0 error:nil] writeToFile:rq atomically:YES]) return @{@"err": @"cannot reach that app"};
    chmod(rq.UTF8String, 0666);
    for (CFTimeInterval end = CACurrentMediaTime() + 5; CACurrentMediaTime() < end;) {
        usleep(20000);
        NSData *d = [NSData dataWithContentsOfFile:rs];
        if (!d.length) continue;
        unlink(rs.UTF8String);
        id r = [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
        return [r isKindOfClass:[NSDictionary class]] ? r : @{@"err": @"bad reply from the app"};
    }
    unlink(rq.UTF8String);
    return @{@"err": @"no answer. Open the app on the iPhone, and reopen it if you just added it"};
}

static UIWindow *pill;
static NSTimer *pilltm;

@interface ZPW : UIWindow
@end
@implementation ZPW
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e
{
    UIView *v = [super hitTest:p withEvent:e];
    return v == self || v == self.rootViewController.view ? nil : v;
}
@end

@interface ZPT : NSObject
+ (void)end;
@end
@implementation ZPT
+ (void)end
{
    CFPreferencesSetAppValue(CFSTR("on"), kCFBooleanFalse, (__bridge CFStringRef)dom);
    CFPreferencesAppSynchronize((__bridge CFStringRef)dom);
    pill.hidden = YES;
}
+ (void)hide
{
    pill.hidden = YES;
}
@end

static void showpill(void)
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!pill) {
            UIWindowScene *ws = nil;
            for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
                if ([s isKindOfClass:[UIWindowScene class]]) { ws = (UIWindowScene *)s; break; }
            CGRect b = UIScreen.mainScreen.bounds;
            pill = ws ? [[ZPW alloc] initWithWindowScene:ws] : [[ZPW alloc] initWithFrame:b];
            pill.frame = b;
            pill.windowLevel = 100000;
            pill.backgroundColor = UIColor.clearColor;
            UIViewController *vc = [UIViewController new];
            vc.view.backgroundColor = UIColor.clearColor;
            pill.rootViewController = vc;
            UIButton *bt = [UIButton buttonWithType:UIButtonTypeSystem];
            bt.frame = CGRectMake((b.size.width - 150) / 2, 50, 150, 26);
            bt.backgroundColor = [UIColor colorWithWhite:0.07 alpha:0.92];
            bt.layer.cornerRadius = 13;
            [bt setTitle:@"MCP connected. Tap to end" forState:UIControlStateNormal];
            [bt setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
            bt.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
            [bt addTarget:[ZPT class] action:@selector(end) forControlEvents:UIControlEventTouchUpInside];
            [vc.view addSubview:bt];
        }
        pill.hidden = NO;
        [pilltm invalidate];
        pilltm = [NSTimer scheduledTimerWithTimeInterval:8 target:[ZPT class] selector:@selector(hide) userInfo:nil repeats:NO];
    });
}

static NSDictionary *handle(NSDictionary *q)
{
    if (!on_()) return @{@"err": @"off. Turn on Zircon MCP in Settings on the iPhone"};
    if (!inapp) showpill();
    NSString *op = str(q, @"op"), *app = str(q, @"app");
    if (!inapp && app.length) return relay(app, q);
    if ([op isEqual:@"apps"]) return @{@"allowed": allowed()};
    if ([op isEqual:@"trace"]) return trace(q);
    if ([op isEqual:@"calls"]) return traced(q);
    if ([op isEqual:@"tree"]) return tree(q);
    if ([op isEqual:@"sys"]) return sys();
    if ([op isEqual:@"class"]) return klass(q);
    if ([op isEqual:@"crashes"]) return crashes(q);
    return @{@"err": @"unknown op"};
}

static void serve(void)
{
    char rq[1200], rs[1200], tp[1200];
    snprintf(rq, sizeof rq, "%s.req", mb);
    snprintf(rs, sizeof rs, "%s.res", mb);
    snprintf(tp, sizeof tp, "%s.tmp", mb);
    NSData *in = [NSData dataWithContentsOfFile:@(rq)];
    unlink(rq);
    if (!in.length || in.length > 65536) return;
    id q = [NSJSONSerialization JSONObjectWithData:in options:0 error:nil];
    NSDictionary *h = @{@"err": @"bad request"};
    deep = 1;
    @try {
        if ([q isKindOfClass:[NSDictionary class]]) h = handle(q);
    } @catch (NSException *e) {
        h = @{@"err": [NSString stringWithFormat:@"%@: %@", e.name, e.reason]};
    }
    NSMutableDictionary *r = [h mutableCopy];
    if ([q isKindOfClass:[NSDictionary class]] && q[@"id"]) r[@"id"] = q[@"id"];
    NSData *o = [NSJSONSerialization dataWithJSONObject:r options:0 error:nil] ?: [@"{\"err\":\"not json\"}" dataUsingEncoding:NSUTF8StringEncoding];
    [o writeToFile:@(tp) atomically:NO];
    chmod(tp, 0666);
    rename(tp, rs);
    deep = 0;
}

__attribute__((constructor)) static void go(void)
{
    NSString *bid = NSBundle.mainBundle.bundleIdentifier;
    if (!bid) return;
    inapp = ![bid isEqualToString:@"com.apple.springboard"];
    Dl_info di;
    if (!dladdr((void *)go, &di) || !di.dli_fname) return;
    const char *cut = strstr(di.dli_fname, "/usr/lib/TweakInject/");
    if (!cut) cut = strstr(di.dli_fname, "/Library/MobileSubstrate/");
    if (!cut) return;
    snprintf(base, sizeof base, "%.*s", (int)(cut - di.dli_fname), di.dli_fname);
    if (inapp) {
        if (![NSBundle.mainBundle.bundlePath hasSuffix:@".app"]) return;
        snprintf(mb, sizeof mb, "%szai", NSTemporaryDirectory().fileSystemRepresentation);
        char m[1200];
        snprintf(m, sizeof m, "%s.on", mb);
        if (access(m, F_OK)) return;
    } else
        snprintf(mb, sizeof mb, "%s/var/mobile/Library/Preferences/com.ra5i.zai", strstr(base, ".jbroot-") ? base : "");
    calls = [NSMutableArray array];
    hooks = [NSMutableDictionary dictionary];
    lk = [NSRecursiveLock new];
    dispatch_source_t tm = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
    dispatch_source_set_timer(tm, DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC, 100 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(tm, ^{
        char rq[1200];
        snprintf(rq, sizeof rq, "%s.req", mb);
        if (access(rq, F_OK) == 0) serve();
    });
    dispatch_resume(tm);
    static dispatch_source_t keep;
    keep = tm;
}
