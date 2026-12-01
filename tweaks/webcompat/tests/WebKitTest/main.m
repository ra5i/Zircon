// WebKit test for ZirconWebCompat (run in the iOS simulator with the injector
// loaded via DYLD_INSERT_LIBRARIES, exactly as a tweak loader would).
//  T1 injection: a new WKWebView's content controller holds exactly one ZIRCON
//     script, and a second web view sharing the configuration adds no duplicate.
//  T2 JavaScriptCore: inside a WebKit page, the shared cases run on the native
//     built-ins, the natives are deleted, the polyfill source is evaluated, the
//     cases run again; both result lists must be identical.
// Output lines start with "ZTEST".
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>

static void say(NSString *s) { printf("ZTEST %s\n", s.UTF8String); fflush(stdout); }

@interface AppDelegate : UIResponder <UIApplicationDelegate, WKNavigationDelegate>
@property (strong, nonatomic) UIWindow *window;
@property (strong, nonatomic) WKWebView *web;
@end

@implementation AppDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)o {
    NSString *dir = NSProcessInfo.processInfo.environment[@"ZIRCON_TEST_DIR"];
    NSString *poly = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@"es2024.js"] encoding:NSUTF8StringEncoding error:nil];
    NSString *cases = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@"cases.js"] encoding:NSUTF8StringEncoding error:nil];
    if (!poly || !cases) { say(@"FAIL cannot read test inputs"); exit(1); }

    WKWebViewConfiguration *cfg = [WKWebViewConfiguration new];
    self.web = [[WKWebView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) configuration:cfg];
    WKWebView *second = [[WKWebView alloc] initWithFrame:CGRectZero configuration:cfg];
    (void)second;
    NSUInteger n = 0;
    for (WKUserScript *s in cfg.userContentController.userScripts)
        if ([s.source isEqualToString:poly] && s.injectionTime == WKUserScriptInjectionTimeAtDocumentStart && !s.isForMainFrameOnly) n++;
    say([NSString stringWithFormat:@"T1 injected_scripts=%lu total_user_scripts=%lu", (unsigned long)n,
         (unsigned long)cfg.userContentController.userScripts.count]);

    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window.rootViewController.view addSubview:self.web];
    [self.window makeKeyAndVisible];

    NSString *body = @
      "const targets = [['Object','groupBy'],['Map','groupBy'],['Promise','withResolvers'],"
      "['String.prototype','isWellFormed'],['String.prototype','toWellFormed'],['Array','fromAsync'],"
      "...['union','intersection','difference','symmetricDifference','isSubsetOf','isSupersetOf','isDisjointFrom'].map(m => ['Set.prototype', m])];"
      "const get = (p) => p.split('.').reduce((o, k) => o[k], globalThis);"
      "const nativePresent = targets.filter(([o, n]) => typeof get(o)[n] === 'function').length;"
      "(0, eval)(cases);"
      "const native = await zirconCases();"
      "for (const [o, n] of targets) delete get(o)[n];"
      "const removed = targets.filter(([o, n]) => typeof get(o)[n] !== 'function').length;"
      "(0, eval)(poly);"
      "const installed = targets.filter(([o, n]) => typeof get(o)[n] === 'function').length;"
      "const viaPoly = await zirconCases();"
      "const a = JSON.parse(native), b = JSON.parse(viaPoly);"
      "let same = 0; const diffs = [];"
      "for (let i = 0; i < a.length; i++) { if (JSON.stringify(a[i]) === JSON.stringify(b[i])) same++; else diffs.push(JSON.stringify(a[i]) + ' vs ' + JSON.stringify(b[i])); }"
      "return JSON.stringify({ nativePresent, removed, installed, cases: a.length, same, diffs: diffs.slice(0, 5), ua: navigator.userAgent });";

    __weak typeof(self) weakSelf = self;
    self.web.navigationDelegate = self;
    objc_setAssociatedObject(self, "body", body, OBJC_ASSOCIATION_RETAIN);
    objc_setAssociatedObject(self, "poly", poly, OBJC_ASSOCIATION_RETAIN);
    objc_setAssociatedObject(self, "cases", cases, OBJC_ASSOCIATION_RETAIN);
    (void)weakSelf;
    [self.web loadHTMLString:@"<!doctype html><title>t</title><p>zircon</p>" baseURL:[NSURL URLWithString:@"https://zircon.test/"]];
    return YES;
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    NSString *body = objc_getAssociatedObject(self, "body");
    [webView callAsyncJavaScript:body
                       arguments:@{ @"poly": objc_getAssociatedObject(self, "poly"), @"cases": objc_getAssociatedObject(self, "cases") }
                         inFrame:nil
                  inContentWorld:WKContentWorld.pageWorld
               completionHandler:^(id result, NSError *error) {
        if (error) say([@"T2 FAIL " stringByAppendingString:error.localizedDescription]);
        else say([@"T2 " stringByAppendingString:[result description]]);
        say(@"DONE");
        exit(0);
    }];
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class)); }
}
