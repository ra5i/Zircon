#import <UIKit/UIKit.h>
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <notify.h>
#include "../rcproto.h"

static NSString *lanip(void)
{
    struct ifaddrs *all = NULL, *p;
    NSString *found = nil;
    if (getifaddrs(&all)) return nil;
    for (p = all; p; p = p->ifa_next) {
        if (!p->ifa_addr || p->ifa_addr->sa_family != AF_INET || !(p->ifa_flags & IFF_UP)) continue;
        if (strncmp(p->ifa_name, "en", 2) && strncmp(p->ifa_name, "bridge", 6)) continue;
        char buf[INET_ADDRSTRLEN];
        struct in_addr a = ((struct sockaddr_in *)p->ifa_addr)->sin_addr;
        inet_ntop(AF_INET, &a, buf, sizeof buf);
        if (!strncmp(buf, "169.254.", 8)) continue;
        found = @(buf);
        if (!strcmp(p->ifa_name, "en0")) break;
    }
    freeifaddrs(all);
    return found;
}

@interface Home : UIViewController
@end

@implementation Home {
    UILabel *head, *line, *addr, *note;
    UIView *dot;
    UIButton *btn;
    int cmdt, stt;
    uint64_t last;
    uint64_t seen;
    int shape;
    double until;
    NSDate *beat;
    NSTimer *tick;
    BOOL shown, pulsing;
}

- (UILabel *)label:(UIFontTextStyle)style color:(UIColor *)c
{
    UILabel *l = [UILabel new];
    l.font = [UIFont preferredFontForTextStyle:style];
    l.adjustsFontForContentSizeCategory = YES;
    l.textColor = c;
    l.numberOfLines = 0;
    l.translatesAutoresizingMaskIntoConstraints = NO;
    return l;
}

- (void)put:(UILabel *)l text:(NSString *)s
{
    if (l.text == s || [l.text isEqualToString:s]) return;
    if (!shown) {
        l.text = s;
        return;
    }
    [UIView transitionWithView:l duration:0.28 options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction animations:^{ l.text = s; } completion:nil];
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    if (shown) return;
    shown = YES;
    NSArray *all = @[head, dot.superview, addr, btn, note];
    int i = 0;
    for (UIView *v in all) {
        [UIView animateWithDuration:0.7 delay:0.06 * i usingSpringWithDamping:0.82 initialSpringVelocity:0.2 options:UIViewAnimationOptionAllowUserInteraction animations:^{
            v.alpha = 1;
            v.transform = CGAffineTransformIdentity;
        } completion:nil];
        i++;
    }
}

- (void)down { [UIView animateWithDuration:0.18 delay:0 usingSpringWithDamping:0.7 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self->btn.transform = CGAffineTransformMakeScale(0.96, 0.96); } completion:nil]; }
- (void)up { [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.55 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self->btn.transform = CGAffineTransformIdentity; } completion:nil]; }

- (void)pulse:(BOOL)on
{
    if (on == pulsing) return;
    pulsing = on;
    [dot.layer removeAnimationForKey:@"pulse"];
    if (!on) return;
    CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"opacity"];
    a.fromValue = @1;
    a.toValue = @0.3;
    a.duration = 1.1;
    a.autoreverses = YES;
    a.repeatCount = HUGE_VALF;
    a.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [dot.layer addAnimation:a forKey:@"pulse"];
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    head = [self label:UIFontTextStyleLargeTitle color:UIColor.labelColor];
    head.text = @"Zircon RC";
    head.font = [UIFont systemFontOfSize:34 weight:UIFontWeightSemibold];
    line = [self label:UIFontTextStyleHeadline color:UIColor.labelColor];
    addr = [self label:UIFontTextStyleCallout color:UIColor.secondaryLabelColor];
    addr.font = [UIFont monospacedSystemFontOfSize:17 weight:UIFontWeightRegular];
    note = [self label:UIFontTextStyleFootnote color:UIColor.secondaryLabelColor];
    dot = [UIView new];
    dot.translatesAutoresizingMaskIntoConstraints = NO;
    dot.layer.cornerRadius = 5;
    dot.isAccessibilityElement = NO;
    btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.translatesAutoresizingMaskIntoConstraints = NO;
    [btn addTarget:self action:@selector(flip) forControlEvents:UIControlEventTouchUpInside];
    [btn addTarget:self action:@selector(down) forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
    [btn addTarget:self action:@selector(up) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[dot, line]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.spacing = 10;
    row.alignment = UIStackViewAlignmentCenter;
    UIStackView *col = [[UIStackView alloc] initWithArrangedSubviews:@[head, row, addr, btn, note]];
    col.axis = UILayoutConstraintAxisVertical;
    col.spacing = 16;
    col.translatesAutoresizingMaskIntoConstraints = NO;
    [col setCustomSpacing:28 afterView:head];
    [col setCustomSpacing:28 afterView:addr];
    [self.view addSubview:col];
    UILayoutGuide *g = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [col.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:24],
        [col.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-24],
        [col.topAnchor constraintEqualToAnchor:g.topAnchor constant:48],
        [dot.widthAnchor constraintEqualToConstant:10],
        [dot.heightAnchor constraintEqualToConstant:10],
        [btn.heightAnchor constraintGreaterThanOrEqualToConstant:52],
    ]];

    for (UIView *v in @[head, row, addr, btn, note]) {
        v.alpha = 0;
        v.transform = CGAffineTransformMakeTranslation(0, 16);
    }
    notify_register_check(ZR_NOTE_CMD, &cmdt);
    notify_register_check(ZR_NOTE_STATE, &stt);
    __weak Home *me = self;
    int tok;
    notify_register_dispatch(ZR_NOTE_STATE, &tok, dispatch_get_main_queue(), ^(int t) { [me pull]; });
    tick = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t) { [me pull]; }];
    [self pull];
}

- (void)flip
{
    BOOL on = last & ZR_ST_HOST;
    notify_set_state(cmdt, on ? ZR_CMD_OFF : ZR_CMD_ON);
    notify_post(ZR_NOTE_CMD);
    [UIImpactFeedbackGenerator.new impactOccurred];
    btn.enabled = NO;
    until = NSDate.date.timeIntervalSinceReferenceDate + 0.8;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self pull]; });
}

- (void)pull
{
    uint64_t v = 0;
    notify_get_state(stt, &v);
    uint64_t b = v >> 8;
    if (b != seen || !beat) {
        seen = b;
        beat = NSDate.date;
    }
    BOOL up = (v & ZR_ST_UP) && -[beat timeIntervalSinceNow] < 6;
    last = v;
    NSString *ip = lanip();
    BOOL host = up && (v & ZR_ST_HOST), live = up && (v & ZR_ST_LIVE), wifi = live && (v & ZR_ST_WIFI);

    int look = host ? 2 : 1;
    if (look != shape) {
        shape = look;
        UIButtonConfiguration *c = host ? UIButtonConfiguration.tintedButtonConfiguration : UIButtonConfiguration.filledButtonConfiguration;
        c.title = host ? @"Stop hosting" : @"Host";
        c.cornerStyle = UIButtonConfigurationCornerStyleLarge;
        if (shown) [UIView transitionWithView:btn duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction animations:^{ self->btn.configuration = c; } completion:nil];
        else btn.configuration = c;
    }
    if (NSDate.date.timeIntervalSinceReferenceDate > until) btn.enabled = up && (host || ip);
    UIColor *dc = live ? UIColor.systemGreenColor : host ? UIColor.systemBlueColor : UIColor.tertiaryLabelColor;
    if (shown) [UIView animateWithDuration:0.4 animations:^{ self->dot.backgroundColor = dc; }];
    else dot.backgroundColor = dc;
    [self pulse:live || host];

    if (!up) {
        [self put:line text:@"Service not running"];
        [self put:addr text:nil];
        [self put:note text:@"The Zircon RC service did not answer. Reinstall the package or respring."];
    } else if (live) {
        [self put:line text:wifi ? @"A computer is connected over Wi-Fi" : @"A computer is connected over USB"];
        [self put:addr text:host ? ip : nil];
        [self put:note text:wifi ? @"Stop hosting to disconnect it." : host ? @"Hosting is also on." : @"Unplug the cable or quit Zircon RC on the computer to disconnect. Tap Host to allow Wi-Fi too."];
    } else if (host) {
        [self put:line text:@"Hosting"];
        [self put:addr text:ip];
        [self put:note text:@"On your computer, open Zircon RC, pick Wireless and press Search. Hosting turns itself off after 30 minutes with no one connected."];
    } else {
        [self put:line text:@"Not hosting"];
        [self put:addr text:ip ? nil : @"No Wi-Fi"];
        [self put:note text:ip ? @"Tap Host to let a paired computer on this Wi-Fi find this iPhone. A computer pairs once, over USB." : @"Join a Wi-Fi network to host."];
    }
    line.accessibilityLabel = [NSString stringWithFormat:@"%@. %@", line.text, addr.text ?: @""];
}

@end

@interface Del : UIResponder <UIApplicationDelegate>
@property(nonatomic, strong) UIWindow *window;
@end

@implementation Del
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)o
{
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [Home new];
    [self.window makeKeyAndVisible];
    return YES;
}
@end

int main(int argc, char **argv)
{
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(Del.class));
    }
}
