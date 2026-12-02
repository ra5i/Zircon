// UIUpdateLink / UIUpdateActionPhase / UIUpdateInfo (iOS 18) on iOS 16,
// driven by CADisplayLink. Difference: actions run on every display-link frame
// while the link is enabled and its view is in a window, whether or not
// requiresContinuousUpdates is set (iOS 18 skips frames with no other UI
// update when it is NO). Low-latency phases never run, as on iOS 18 when
// low-latency dispatch is not confirmed.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "ZRCompat.h"

ZR_CLASS(UIUpdateActionPhase)
@interface ZRUpdateActionPhase : ZRCompatObject
@property (nonatomic, readonly) NSInteger order;
@property (nonatomic, readonly, copy) NSString *name;
@end

@implementation ZRUpdateActionPhase
- (instancetype)initWithOrder:(NSInteger)order name:(NSString *)name {
    if ((self = [super init])) { _order = order; _name = [name copy]; }
    return self;
}
- (NSString *)description { return [NSString stringWithFormat:@"<UIUpdateActionPhase %@>", _name]; }
+ (instancetype)zr_phase:(NSInteger)order name:(NSString *)name {
    static NSMutableDictionary *phases; static dispatch_once_t once;
    dispatch_once(&once, ^{ phases = [NSMutableDictionary new]; });
    @synchronized (phases) {
        ZRUpdateActionPhase *p = phases[@(order)];
        if (!p) { p = [[self alloc] initWithOrder:order name:name]; phases[@(order)] = p; }
        return p;
    }
}
+ (instancetype)afterUpdateScheduled { return [self zr_phase:0 name:@"afterUpdateScheduled"]; }
+ (instancetype)beforeEventDispatch { return [self zr_phase:1 name:@"beforeEventDispatch"]; }
+ (instancetype)afterEventDispatch { return [self zr_phase:2 name:@"afterEventDispatch"]; }
+ (instancetype)beforeLowLatencyEventDispatch { return [self zr_phase:3 name:@"beforeLowLatencyEventDispatch"]; }
+ (instancetype)afterLowLatencyEventDispatch { return [self zr_phase:4 name:@"afterLowLatencyEventDispatch"]; }
+ (instancetype)beforeCADisplayLinkDispatch { return [self zr_phase:5 name:@"beforeCADisplayLinkDispatch"]; }
+ (instancetype)afterCADisplayLinkDispatch { return [self zr_phase:6 name:@"afterCADisplayLinkDispatch"]; }
+ (instancetype)beforeCATransactionCommit { return [self zr_phase:7 name:@"beforeCATransactionCommit"]; }
+ (instancetype)afterCATransactionCommit { return [self zr_phase:8 name:@"afterCATransactionCommit"]; }
+ (instancetype)beforeLowLatencyCATransactionCommit { return [self zr_phase:9 name:@"beforeLowLatencyCATransactionCommit"]; }
+ (instancetype)afterLowLatencyCATransactionCommit { return [self zr_phase:10 name:@"afterLowLatencyCATransactionCommit"]; }
+ (instancetype)afterUpdateComplete { return [self zr_phase:11 name:@"afterUpdateComplete"]; }
- (BOOL)zr_isLowLatency { return _order == 3 || _order == 4 || _order == 9 || _order == 10; }
@end

ZR_CLASS(UIUpdateInfo)
@interface ZRUpdateInfo : ZRCompatObject
@property (nonatomic) NSTimeInterval modelTime, completionDeadlineTime, estimatedPresentationTime;
@end
@implementation ZRUpdateInfo
+ (instancetype)currentUpdateInfoForWindowScene:(id)scene { return nil; }
+ (instancetype)currentUpdateInfoForView:(id)view { return nil; }
- (BOOL)isImmediatePresentationExpected { return NO; }
- (BOOL)isLowLatencyEventDispatchConfirmed { return NO; }
- (BOOL)isPerformingLowLatencyPhases { return NO; }
@end

@interface ZRUpdateAction : NSObject
@property (nonatomic, strong) ZRUpdateActionPhase *phase;
@property (nonatomic, copy) void (^handler)(id link, id info);
@property (nonatomic, weak) id target;
@property (nonatomic) SEL selector;
@property (nonatomic) NSUInteger seq;
@end
@implementation ZRUpdateAction @end

// Breaks the CADisplayLink -> target retain.
@interface ZRWeakTicker : NSObject
@property (nonatomic, weak) id owner;
@end
@implementation ZRWeakTicker
- (void)tick:(CADisplayLink *)l { [self.owner performSelector:@selector(zr_tick:) withObject:l]; }
@end

ZR_CLASS(UIUpdateLink)
@interface ZRUpdateLink : ZRCompatObject
@property (nonatomic, weak) UIView *view;
@property (nonatomic, weak) UIWindowScene *windowScene;
@property (nonatomic, getter=isEnabled) BOOL enabled;
@property (nonatomic) BOOL requiresContinuousUpdates, wantsLowLatencyEventDispatch, wantsImmediatePresentation;
@property (nonatomic) CAFrameRateRange preferredFrameRateRange;
@end

@implementation ZRUpdateLink {
    NSMutableArray<ZRUpdateAction *> *_actions;
    CADisplayLink *_link;
    ZRUpdateInfo *_current;
    NSUInteger _seq;
}
- (instancetype)initZR {
    if ((self = [super init])) { _actions = [NSMutableArray new]; _preferredFrameRateRange = CAFrameRateRangeDefault; }
    return self;
}
+ (instancetype)updateLinkForView:(UIView *)view { ZRUpdateLink *l = [[self alloc] initZR]; l.view = view; return l; }
+ (instancetype)updateLinkForWindowScene:(UIWindowScene *)scene { ZRUpdateLink *l = [[self alloc] initZR]; l.windowScene = scene; return l; }
+ (instancetype)updateLinkForView:(UIView *)view actionHandler:(id)h { ZRUpdateLink *l = [self updateLinkForView:view]; [l addActionWithHandler:h]; return l; }
+ (instancetype)updateLinkForView:(UIView *)view actionTarget:(id)t selector:(SEL)s { ZRUpdateLink *l = [self updateLinkForView:view]; [l addActionWithTarget:t selector:s]; return l; }
+ (instancetype)updateLinkForWindowScene:(UIWindowScene *)scene actionHandler:(id)h { ZRUpdateLink *l = [self updateLinkForWindowScene:scene]; [l addActionWithHandler:h]; return l; }
+ (instancetype)updateLinkForWindowScene:(UIWindowScene *)scene actionTarget:(id)t selector:(SEL)s { ZRUpdateLink *l = [self updateLinkForWindowScene:scene]; [l addActionWithTarget:t selector:s]; return l; }

- (void)zr_add:(ZRUpdateAction *)a {
    a.seq = _seq++;
    [_actions addObject:a];
    [_actions sortUsingComparator:^NSComparisonResult(ZRUpdateAction *x, ZRUpdateAction *y) {
        if (x.phase.order != y.phase.order) return x.phase.order < y.phase.order ? NSOrderedAscending : NSOrderedDescending;
        return x.seq < y.seq ? NSOrderedAscending : NSOrderedDescending;
    }];
}
- (void)addActionToPhase:(ZRUpdateActionPhase *)phase handler:(void (^)(id, id))handler {
    ZRUpdateAction *a = [ZRUpdateAction new]; a.phase = phase; a.handler = handler; [self zr_add:a];
}
- (void)addActionToPhase:(ZRUpdateActionPhase *)phase target:(id)target selector:(SEL)selector {
    ZRUpdateAction *a = [ZRUpdateAction new]; a.phase = phase; a.target = target; a.selector = selector; [self zr_add:a];
}
- (void)addActionWithHandler:(void (^)(id, id))handler { [self addActionToPhase:[ZRUpdateActionPhase beforeCADisplayLinkDispatch] handler:handler]; }
- (void)addActionWithTarget:(id)target selector:(SEL)selector { [self addActionToPhase:[ZRUpdateActionPhase beforeCADisplayLinkDispatch] target:target selector:selector]; }

- (void)setEnabled:(BOOL)enabled {
    if (_enabled == enabled) return;
    _enabled = enabled;
    if (enabled) {
        ZRWeakTicker *t = [ZRWeakTicker new]; t.owner = self;
        _link = [CADisplayLink displayLinkWithTarget:t selector:@selector(tick:)];
        _link.preferredFrameRateRange = _preferredFrameRateRange;
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    } else {
        [_link invalidate]; _link = nil;
    }
}
- (void)setPreferredFrameRateRange:(CAFrameRateRange)r { _preferredFrameRateRange = r; _link.preferredFrameRateRange = r; }
- (ZRUpdateInfo *)currentUpdateInfo { return _current; }

- (void)zr_tick:(CADisplayLink *)l {
    UIView *v = self.view;
    if (v && !v.window) return;               // iOS 18: the link follows its view's window
    if (!v && !self.windowScene) return;
    ZRUpdateInfo *info = [ZRUpdateInfo new];
    info.modelTime = l.timestamp;
    info.completionDeadlineTime = l.targetTimestamp;
    info.estimatedPresentationTime = l.targetTimestamp;
    _current = info;
    for (ZRUpdateAction *a in [_actions copy]) {
        if ([a.phase zr_isLowLatency]) continue;
        if (a.handler) a.handler(self, info);
        else if (a.target && a.selector) {
            NSMethodSignature *sig = [a.target methodSignatureForSelector:a.selector];
            NSUInteger n = sig ? sig.numberOfArguments : 2;
            if (n <= 2) ((void (*)(id, SEL))objc_msgSend)(a.target, a.selector);
            else if (n == 3) ((void (*)(id, SEL, id))objc_msgSend)(a.target, a.selector, self);
            else ((void (*)(id, SEL, id, id))objc_msgSend)(a.target, a.selector, self, info);
        }
    }
    _current = nil;
}
- (void)dealloc { [_link invalidate]; }
@end
