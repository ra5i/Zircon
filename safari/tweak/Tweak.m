// ZIRCON Safari tweak: installs rule ZS-0001 (media-query range syntax) into
// MobileSafari's web views as a WKUserScript. The script itself checks the
// page host and the engine, so it does nothing on other sites or on engines
// that already support range syntax. No network, no logging, no UA changes.
#import <WebKit/WebKit.h>
#import <objc/runtime.h>
#include "rules.h"   // generated: static const char kZirconRules[]

static NSString *const kMarker = @"/*ZIRCON-ZS-0001*/";
static id (*origInit)(id, SEL, CGRect, WKWebViewConfiguration *);

static void addRules(WKWebViewConfiguration *config) {
    WKUserContentController *ucc = config.userContentController;
    if (!ucc) return;
    for (WKUserScript *s in ucc.userScripts)
        if ([s.source hasPrefix:kMarker]) return;
    NSString *src = [kMarker stringByAppendingString:[NSString stringWithUTF8String:kZirconRules]];
    [ucc addUserScript:[[WKUserScript alloc] initWithSource:src
                                              injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                           forMainFrameOnly:YES]];
}

static id hookedInit(id self, SEL _cmd, CGRect frame, WKWebViewConfiguration *config) {
    if (config) addRules(config);
    return origInit(self, _cmd, frame, config);
}

__attribute__((constructor)) static void zirconInit(void) {
    Method m = class_getInstanceMethod([WKWebView class], @selector(initWithFrame:configuration:));
    if (m) origInit = (void *)method_setImplementation(m, (IMP)hookedInit);
}
