// iOS 17-18 HealthKit, AuthenticationServices, PencilKit and UIKit APIs used by
// the Claude app, for iOS 16.
#import <UIKit/UIKit.h>
#import <AuthenticationServices/AuthenticationServices.h>
#import "ZRCompat.h"

#pragma mark - HealthKit identifiers (value = name, as on iOS 17/18). iOS 16
// HealthKit does not know them: +[HKQuantityType quantityTypeForIdentifier:]
// returns nil for them.
#define ZR_HK(n) ZR_EXPORT NSString *const HKQuantityTypeIdentifier##n = @"HKQuantityTypeIdentifier" #n;
ZR_HK(CyclingCadence) ZR_HK(CyclingFunctionalThresholdPower) ZR_HK(CyclingPower) ZR_HK(CyclingSpeed)
ZR_HK(DistanceCrossCountrySkiing) ZR_HK(DistancePaddleSports) ZR_HK(DistanceRowing) ZR_HK(DistanceSkatingSports)
ZR_HK(EstimatedWorkoutEffortScore) ZR_HK(PhysicalEffort) ZR_HK(TimeInDaylight) ZR_HK(WorkoutEffortScore)
// Gemini 1.2026
ZR_HK(CrossCountrySkiingSpeed) ZR_HK(PaddleSportsSpeed) ZR_HK(RowingSpeed)

#pragma mark - ASWebAuthenticationSessionCallback (iOS 17.4)

ZR_CLASS(ASWebAuthenticationSessionCallback)
@interface ZRWebAuthenticationSessionCallback : ZRCompatObject
@property (nonatomic, copy) NSString *customScheme, *httpsHost, *httpsPath;
@end
@implementation ZRWebAuthenticationSessionCallback
+ (instancetype)callbackWithCustomScheme:(NSString *)scheme { ZRWebAuthenticationSessionCallback *c = [self new]; c.customScheme = scheme; return c; }
+ (instancetype)callbackWithHTTPSHost:(NSString *)host path:(NSString *)path {
    ZRWebAuthenticationSessionCallback *c = [self new]; c.httpsHost = host; c.httpsPath = path; return c;
}
- (BOOL)matchesURL:(NSURL *)url {
    if (self.customScheme) return [url.scheme caseInsensitiveCompare:self.customScheme] == NSOrderedSame;
    return [url.scheme isEqualToString:@"https"] && [url.host caseInsensitiveCompare:self.httpsHost] == NSOrderedSame
        && [url.path isEqualToString:self.httpsPath];
}
@end

// -initWithURL:callback:completionHandler: -> iOS 12 -initWithURL:callbackURLScheme:completionHandler:.
// iOS 16 completes a session only on a custom-scheme redirect, so an HTTPS
// callback (host + path) cannot finish the session there; it is passed as the
// scheme "https" and reported once.
static id zr_authInitWithCallback(ASWebAuthenticationSession *self, SEL _cmd, NSURL *url,
                                  ZRWebAuthenticationSessionCallback *callback, ASWebAuthenticationSessionCompletionHandler handler) {
    NSString *scheme = callback.customScheme;
    if (!scheme) {
        zr_note_once(@"ASWebAuthenticationSession: HTTPS callbacks are not supported by iOS 16");
        scheme = @"https";
    }
    return [self initWithURL:url callbackURLScheme:scheme completionHandler:handler];
}

#pragma mark - PencilKit tool picker items (iOS 18), UITextSelectionDisplayInteraction (iOS 17)

ZR_CLASS(PKToolPickerItem)
@interface ZRToolPickerItem : ZRCompatObject
@property (nonatomic, copy) NSString *identifier;
@end
@implementation ZRToolPickerItem
@end

ZR_CLASS(PKToolPickerInkingItem)
@interface ZRToolPickerInkingItem : ZRToolPickerItem
@property (nonatomic, copy) NSString *inkType;
@property (nonatomic, strong) UIColor *color;
@property (nonatomic) CGFloat width;
@end
@implementation ZRToolPickerInkingItem
- (instancetype)initWithInkType:(NSString *)inkType { if ((self = [super init])) _inkType = [inkType copy]; return self; }
- (instancetype)initWithInkType:(NSString *)inkType color:(UIColor *)c { if ((self = [self initWithInkType:inkType])) _color = c; return self; }
- (instancetype)initWithInkType:(NSString *)inkType color:(UIColor *)c width:(CGFloat)w { if ((self = [self initWithInkType:inkType color:c])) _width = w; return self; }
- (instancetype)initWithInkType:(NSString *)inkType color:(UIColor *)c width:(CGFloat)w identifier:(NSString *)i { if ((self = [self initWithInkType:inkType color:c width:w])) self.identifier = i; return self; }
@end

// iOS 16 text views draw their own selection; a custom text input that adds
// this interaction gets no system selection UI.
ZR_CLASS(UITextSelectionDisplayInteraction)
@interface ZRTextSelectionDisplayInteraction : ZRCompatObject
@property (nonatomic, weak) id textInput, delegate;
@property (nonatomic, weak) UIView *view;
@property (nonatomic, getter=isActivated) BOOL activated;
@end
@implementation ZRTextSelectionDisplayInteraction
- (instancetype)initWithTextInput:(id)textInput delegate:(id)delegate {
    if ((self = [super init])) { _textInput = textInput; _delegate = delegate; }
    zr_note_once(@"UITextSelectionDisplayInteraction: no system selection UI on iOS 16");
    return self;
}
- (void)willMoveToView:(UIView *)view {}
- (void)didMoveToView:(UIView *)view { _view = view; }
- (void)setNeedsSelectionUpdate {}
- (void)layoutManagedSubviews {}
@end

__attribute__((constructor)) static void zr_install_claude_apis(void) {
    @autoreleasepool {
        zr_add_if_missing([ASWebAuthenticationSession class], @selector(initWithURL:callback:completionHandler:),
                          (IMP)zr_authInitWithCallback, "@@:@@@?");
    }
}
