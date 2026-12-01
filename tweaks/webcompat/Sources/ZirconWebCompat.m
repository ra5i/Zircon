// ZirconWebCompat — adds modern ECMAScript built-ins that the running WebKit
// lacks to every page loaded by the host app (Safari, SFSafariViewController).
//
// Mechanism: when a WKWebView is created, a document-start user script with the
// polyfills (polyfills/es2024.js, compiled into this image) is added to its
// configuration's user content controller, once per controller. The script only
// defines built-ins that are missing, so it is inert on a newer engine.
// It does not read, send or store page data.

#import <Foundation/Foundation.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>

extern const char zircon_webcompat_js[];           // generated: build/polyfills.c
extern const unsigned long zircon_webcompat_js_len;

static const void *kZirconInstalled = &kZirconInstalled;
static IMP sOrigInit;

static void ZirconInstall(WKWebViewConfiguration *configuration) {
    WKUserContentController *ucc = configuration.userContentController;
    if (!ucc || objc_getAssociatedObject(ucc, kZirconInstalled)) return;
    NSString *source = [[NSString alloc] initWithBytes:zircon_webcompat_js
                                                length:zircon_webcompat_js_len
                                              encoding:NSUTF8StringEncoding];
    if (!source) return;
    WKUserScript *script = [[WKUserScript alloc] initWithSource:source
                                                  injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                               forMainFrameOnly:NO];
    [ucc addUserScript:script];
    objc_setAssociatedObject(ucc, kZirconInstalled, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static id ZirconInitWithFrame(WKWebView *self, SEL _cmd, CGRect frame, WKWebViewConfiguration *configuration) {
    if (configuration) ZirconInstall(configuration);
    return ((id (*)(id, SEL, CGRect, WKWebViewConfiguration *))sOrigInit)(self, _cmd, frame, configuration);
}

__attribute__((constructor)) static void ZirconWebCompatLoad(void) {
    Class cls = objc_getClass("WKWebView");
    SEL sel = @selector(initWithFrame:configuration:);
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (!m) return;                                    // WebKit not loaded in this process
    sOrigInit = method_setImplementation(m, (IMP)ZirconInitWithFrame);
}
