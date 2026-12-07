// Smaller UIKit iOS 17/18 APIs on iOS 16.
#import <UIKit/UIKit.h>
#import "ZRCompat.h"

#pragma mark - Constants

ZR_EXPORT NSString *const UIAccessibilityPriorityHigh = @"UIAccessibilityPriorityHigh";
ZR_EXPORT NSString *const UIAccessibilitySpeechAttributeAnnouncementPriority = @"UIAccessibilitySpeechAttributeAnnouncementPriority";
// iOS 17 value is 1<<53. iOS 16 VoiceOver does not know the bit, so 0 is used:
// adding it to a view's traits changes nothing there, and tests for it are false.
ZR_EXPORT const UIAccessibilityTraits UIAccessibilityTraitToggleButton = 0;

#pragma mark - UIShape (shape description only: iOS 16 has no hover/shape consumers)

ZR_CLASS(UIShape)
@interface ZRShape : ZRCompatObject <NSCopying>
@property (nonatomic) NSInteger kind;           // 0 rect, 1 capsule, 2 circle, 3 fixed rect, 4 path
@property (nonatomic) CGFloat cornerRadius;
@property (nonatomic) CGRect rect;
@property (nonatomic, copy) UIBezierPath *path;
@end
@implementation ZRShape
+ (instancetype)zr_kind:(NSInteger)k { ZRShape *s = [self new]; s.kind = k; return s; }
+ (instancetype)rectShape { return [self zr_kind:0]; }
+ (instancetype)capsuleShape { return [self zr_kind:1]; }
+ (instancetype)circleShape { return [self zr_kind:2]; }
+ (instancetype)rectShapeWithCornerRadius:(CGFloat)r { ZRShape *s = [self zr_kind:0]; s.cornerRadius = r; return s; }
+ (instancetype)rectShapeWithCornerRadius:(CGFloat)r cornerCurve:(NSInteger)c { return [self rectShapeWithCornerRadius:r]; }
+ (instancetype)rectShapeWithCornerRadius:(CGFloat)r cornerCurve:(NSInteger)c maskedCorners:(NSUInteger)m { return [self rectShapeWithCornerRadius:r]; }
+ (instancetype)fixedRectShapeWithRect:(CGRect)rect { ZRShape *s = [self zr_kind:3]; s.rect = rect; return s; }
+ (instancetype)fixedRectShapeWithRect:(CGRect)rect cornerRadius:(CGFloat)r { ZRShape *s = [self fixedRectShapeWithRect:rect]; s.cornerRadius = r; return s; }
+ (instancetype)fixedRectShapeWithRect:(CGRect)rect cornerRadius:(CGFloat)r cornerCurve:(NSInteger)c maskedCorners:(NSUInteger)m { return [self fixedRectShapeWithRect:rect cornerRadius:r]; }
+ (instancetype)shapeWithBezierPath:(UIBezierPath *)p { ZRShape *s = [self zr_kind:4]; s.path = p; return s; }
+ (instancetype)shapeWithProvider:(id)provider { return [self rectShape]; }
- (instancetype)shapeByApplyingInsets:(UIEdgeInsets)i { return [self copy]; }
- (instancetype)shapeByApplyingInset:(CGFloat)i { return [self copy]; }
- (id)copyWithZone:(NSZone *)zone {
    ZRShape *s = [[self class] new]; s.kind = _kind; s.cornerRadius = _cornerRadius; s.rect = _rect; s.path = _path; return s;
}
@end

#pragma mark - UIHoverStyle (+ UIView.hoverStyle)

ZR_CLASS(UIHoverStyle)
@interface ZRHoverStyle : ZRCompatObject <NSCopying>
@property (nonatomic, strong) id effect;
@property (nonatomic, strong) id shape;
@property (nonatomic, getter=isEnabled) BOOL enabled;
@end
@implementation ZRHoverStyle
+ (instancetype)styleWithEffect:(id)effect shape:(id)shape { ZRHoverStyle *s = [self new]; s.effect = effect; s.shape = shape; s.enabled = YES; return s; }
+ (instancetype)styleWithShape:(id)shape { return [self styleWithEffect:nil shape:shape]; }
+ (instancetype)automaticStyle { return [self styleWithEffect:nil shape:nil]; }
- (id)copyWithZone:(NSZone *)zone { ZRHoverStyle *s = [[self class] styleWithEffect:_effect shape:_shape]; s.enabled = _enabled; return s; }
@end

static const void *kZRHoverStyle = &kZRHoverStyle;
static id zr_hoverStyle(id self, SEL _cmd) { return objc_getAssociatedObject(self, kZRHoverStyle); }
static void zr_setHoverStyle(id self, SEL _cmd, id style) {
    objc_setAssociatedObject(self, kZRHoverStyle, style, OBJC_ASSOCIATION_COPY_NONATOMIC);   // no visual effect on iOS 16
}

#pragma mark - Scene activation

ZR_CLASS(UISceneSessionActivationRequest)
@interface ZRSceneSessionActivationRequest : ZRCompatObject <NSCopying>
@property (nonatomic, copy) NSString *role;
@property (nonatomic, strong) UISceneSession *session;
@property (nonatomic, strong) NSUserActivity *userActivity;
@property (nonatomic, copy) UISceneActivationRequestOptions *options;
@end
@implementation ZRSceneSessionActivationRequest
+ (instancetype)request { return [self requestWithRole:UIWindowSceneSessionRoleApplication]; }
+ (instancetype)requestWithRole:(NSString *)role { ZRSceneSessionActivationRequest *r = [self new]; r.role = role; return r; }
+ (instancetype)requestWithSession:(UISceneSession *)s { ZRSceneSessionActivationRequest *r = [self requestWithRole:s.role]; r.session = s; return r; }
- (id)copyWithZone:(NSZone *)zone {
    ZRSceneSessionActivationRequest *r = [[self class] requestWithRole:_role]; r.session = _session; r.userActivity = _userActivity; r.options = _options; return r;
}
@end

static void zr_activateSceneSession(UIApplication *self, SEL _cmd, ZRSceneSessionActivationRequest *req, void (^errorHandler)(NSError *)) {
    [self requestSceneSessionActivation:req.session userActivity:req.userActivity options:req.options errorHandler:errorHandler];
}

ZR_CLASS(UIWindowSceneProminentPlacement)
@interface ZRWindowSceneProminentPlacement : ZRCompatObject <NSCopying>
@end
@implementation ZRWindowSceneProminentPlacement
+ (instancetype)prominentPlacement { return [self new]; }
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

#pragma mark - Text item menus (delegate API: iOS 16 never asks for them)

ZR_CLASS(UITextItemMenuConfiguration)
@interface ZRTextItemMenuConfiguration : ZRCompatObject
@property (nonatomic, strong) UIMenu *menu;
@property (nonatomic, strong) id preview;
@end
@implementation ZRTextItemMenuConfiguration
+ (instancetype)configurationWithMenu:(UIMenu *)menu { return [self configurationWithPreview:nil menu:menu]; }
+ (instancetype)configurationWithPreview:(id)preview menu:(UIMenu *)menu { ZRTextItemMenuConfiguration *c = [self new]; c.menu = menu; c.preview = preview; return c; }
@end

#pragma mark - Methods on existing classes

static void zr_setTabBarHidden(UITabBarController *self, SEL _cmd, BOOL hidden, BOOL animated) {
    UITabBar *bar = self.tabBar;
    if (bar.hidden == hidden) return;
    if (!animated) { bar.hidden = hidden; return; }
    if (!hidden) { bar.alpha = 0; bar.hidden = NO; }
    [UIView animateWithDuration:0.25 animations:^{ bar.alpha = hidden ? 0 : 1; }
                     completion:^(BOOL done) { if (hidden) { bar.hidden = YES; bar.alpha = 1; } }];
}
static BOOL zr_isTabBarHidden(UITabBarController *self, SEL _cmd) { return self.tabBar.hidden; }
static void zr_stopScrollingAndZooming(UIScrollView *self, SEL _cmd) {
    [self setContentOffset:self.contentOffset animated:NO];
    if (self.zooming) [self setZoomScale:self.zoomScale animated:NO];
}
// UIScrollView.contentAlignmentPoint (iOS 17.4): where content smaller than the view
// sits. iOS 16 always places it at the top-left, which is the default (0,0); the value
// is stored so the getter returns what was set.
static const void *kZRContentAlignmentPoint = &kZRContentAlignmentPoint;
static CGPoint zr_contentAlignmentPoint(UIScrollView *self, SEL _cmd) {
    NSValue *v = objc_getAssociatedObject(self, kZRContentAlignmentPoint);
    return v ? v.CGPointValue : CGPointZero;
}
static void zr_setContentAlignmentPoint(UIScrollView *self, SEL _cmd, CGPoint p) {
    objc_setAssociatedObject(self, kZRContentAlignmentPoint, [NSValue valueWithCGPoint:p], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void zr_setSymbolImageWithTransition(UIImageView *self, SEL _cmd, UIImage *image, id transition) { self.image = image; }

__attribute__((constructor)) static void zr_install_uikit_misc(void) {
    @autoreleasepool {
        zr_add_if_missing([UIView class], @selector(hoverStyle), (IMP)zr_hoverStyle, "@@:");
        zr_add_if_missing([UIView class], @selector(setHoverStyle:), (IMP)zr_setHoverStyle, "v@:@");
        zr_add_if_missing([UIApplication class], @selector(activateSceneSessionForRequest:errorHandler:), (IMP)zr_activateSceneSession, "v@:@@?");
        zr_add_if_missing([UITabBarController class], @selector(setTabBarHidden:animated:), (IMP)zr_setTabBarHidden, "v@:BB");
        zr_add_if_missing([UITabBarController class], @selector(isTabBarHidden), (IMP)zr_isTabBarHidden, "B@:");
        zr_add_if_missing([UIScrollView class], @selector(stopScrollingAndZooming), (IMP)zr_stopScrollingAndZooming, "v@:");
        zr_add_if_missing([UIScrollView class], @selector(contentAlignmentPoint), (IMP)zr_contentAlignmentPoint, "{CGPoint=dd}@:");
        zr_add_if_missing([UIScrollView class], @selector(setContentAlignmentPoint:), (IMP)zr_setContentAlignmentPoint, "v@:{CGPoint=dd}");
        zr_add_if_missing([UIImageView class], @selector(setSymbolImage:withContentTransition:), (IMP)zr_setSymbolImageWithTransition, "v@:@@");
    }
}

#pragma mark - iOS 17/18 constants and classes added for Gmail

ZR_EXPORT NSString *const UIAccessibilityPriorityLow = @"UIAccessibilityPriorityLow";
// iOS 17 extra-large title styles (36 / 28 pt) do not exist on iOS 16; they
// are given the largest iOS 16 style (UIFontTextStyleLargeTitle, 34 pt).
ZR_EXPORT NSString *const UIFontTextStyleExtraLargeTitle = @"UICTFontTextStyleTitle0";
ZR_EXPORT NSString *const UIFontTextStyleExtraLargeTitle2 = @"UICTFontTextStyleTitle0";
ZR_EXPORT NSString *const UIMenuAutoFill = @"com.apple.menu.autofill";
ZR_EXPORT NSString *const kCIImageExpandToHDR = @"kCIImageExpandToHDR";   // ignored by iOS 16 Core Image

// Zoom transitions (iOS 18): kept as values; iOS 16 pushes and presents with
// the standard transition.
ZR_CLASS(UIViewControllerTransition)
@interface ZRViewControllerTransition : ZRCompatObject
@property (nonatomic, strong) id options;
@property (nonatomic, copy) id sourceViewProvider;
@end
@implementation ZRViewControllerTransition
+ (instancetype)zoomWithOptions:(id)options sourceViewProvider:(id)provider {
    ZRViewControllerTransition *t = [self new]; t.options = options; t.sourceViewProvider = provider; return t;
}
+ (instancetype)coverVertical { return [self new]; }
+ (instancetype)flipHorizontal { return [self new]; }
+ (instancetype)crossDissolve { return [self new]; }
+ (instancetype)partialCurl { return [self new]; }
@end

// MetricKit (iOS 17): only produced by MetricKit itself, which never does so on iOS 16.
ZR_CLASS(MXCrashDiagnosticObjectiveCExceptionReason)
@interface ZRCrashDiagnosticObjectiveCExceptionReason : ZRCompatObject
@end
@implementation ZRCrashDiagnosticObjectiveCExceptionReason
- (NSString *)composedMessage { return @""; }
- (NSString *)formatString { return @""; }
- (NSArray *)arguments { return @[]; }
- (NSString *)exceptionType { return @""; }
- (NSString *)className { return @""; }
- (NSString *)exceptionName { return @""; }
@end
