#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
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

static BOOL on_(void)
{
    CFPreferencesAppSynchronize((__bridge CFStringRef)dom);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("on"), (__bridge CFStringRef)dom));
    if (!v) v = CFBridgingRelease(CFPreferencesCopyValue(CFSTR("on"), (__bridge CFStringRef)dom, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
    if (!v) v = [[[NSUserDefaults alloc] initWithSuiteName:dom] objectForKey:@"on"];
    return [v boolValue];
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
    return t.length > n ? [t substringToIndex:n] : t;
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
    NSString *al = v.accessibilityLabel;
    if (al.length) o[@"label"] = cut(al, 120);
    NSString *ai = v.accessibilityIdentifier;
    if (ai.length) o[@"id"] = cut(ai, 120);
    id r = v.nextResponder;
    if ([r isKindOfClass:[UIViewController class]]) o[@"vc"] = NSStringFromClass([r class]);
    if (d < maxd && v.subviews.count) {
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
    int maxd = [q[@"depth"] intValue] ?: 30;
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
        return @{@"process": @"SpringBoard", @"nodes": @(n), @"capped": @(n > NMAX), @"windows": ws};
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
    NSString *nm = q[@"name"], *fd = q[@"find"];
    if (nm.length) {
        Class c = NSClassFromString(nm);
        if (!c) return @{@"err": @"no such class"};
        NSMutableArray *chain = [NSMutableArray array];
        for (Class s = class_getSuperclass(c); s; s = class_getSuperclass(s)) [chain addObject:NSStringFromClass(s)];
        return @{@"class": nm, @"super": chain, @"instance": meths(c), @"classm": meths(object_getClass(c))};
    }
    if (!fd.length) return @{@"err": @"give name or find"};
    NSString *pre = q[@"prefix"] ?: @"SB";
    BOOL sel = [q[@"in"] isEqual:@"sel"];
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
        for (NSString *m in meths(cs[i]))
            if ([m rangeOfString:fd options:NSCaseInsensitiveSearch].location != NSNotFound && hit.count < 200) [hit addObject:[NSString stringWithFormat:@"%s %@", cn, m]];
    }
    free(cs);
    return @{@"hits": hit, @"capped": @(hit.count >= 200)};
}

#define CRASH "/var/mobile/Library/Logs/CrashReporter"

static NSDictionary *crashes(NSDictionary *q)
{
    NSString *nm = q[@"name"];
    if (nm.length) {
        if ([nm containsString:@"/"] || [nm hasPrefix:@"."]) return @{@"err": @"bad name"};
        NSData *d = [NSData dataWithContentsOfFile:[@CRASH "/" stringByAppendingString:nm]];
        if (!d) return @{@"err": @"cannot read"};
        if (d.length > 300000) d = [d subdataWithRange:NSMakeRange(0, 300000)];
        return @{@"name": nm, @"text": [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"(not text)"};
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
            [bt setTitle:@"AI connected. Tap to end" forState:UIControlStateNormal];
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
    showpill();
    NSString *op = q[@"op"];
    if ([op isEqual:@"tree"]) return tree(q);
    if ([op isEqual:@"sys"]) return sys();
    if ([op isEqual:@"class"]) return klass(q);
    if ([op isEqual:@"crashes"]) return crashes(q);
    return @{@"err": @"unknown op"};
}

static char mb[1100];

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
    NSMutableDictionary *r = [([q isKindOfClass:[NSDictionary class]] ? handle(q) : @{@"err": @"bad request"}) mutableCopy];
    if ([q isKindOfClass:[NSDictionary class]] && q[@"id"]) r[@"id"] = q[@"id"];
    NSData *o = [NSJSONSerialization dataWithJSONObject:r options:0 error:nil] ?: [@"{\"err\":\"not json\"}" dataUsingEncoding:NSUTF8StringEncoding];
    [o writeToFile:@(tp) atomically:NO];
    chmod(tp, 0666);
    rename(tp, rs);
}

__attribute__((constructor)) static void go(void)
{
    if (![[[NSBundle mainBundle] bundleIdentifier] isEqualToString:@"com.apple.springboard"]) return;
    Dl_info di;
    if (!dladdr((void *)go, &di) || !di.dli_fname) return;
    const char *cut = strstr(di.dli_fname, "/usr/lib/TweakInject/");
    if (!cut) cut = strstr(di.dli_fname, "/Library/MobileSubstrate/");
    if (!cut) return;
    snprintf(mb, sizeof mb, "%.*s/var/mobile/Library/Preferences/com.ra5i.zai", (int)(cut - di.dli_fname), di.dli_fname);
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
