// AVFAudio / AVFoundation / AuthenticationServices / CoreML / Network /
// Accessibility / EventKit APIs from iOS 17-18 on iOS 16.
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <AuthenticationServices/AuthenticationServices.h>
#import <EventKit/EventKit.h>
#import <Network/Network.h>
#import "ZRCompat.h"

#pragma mark - AVAudioApplication -> AVAudioSession (same FourCC permission values)

ZR_CLASS(AVAudioApplication)
@interface ZRAudioApplication : ZRCompatObject
@end
@implementation ZRAudioApplication
+ (instancetype)sharedInstance {
    static ZRAudioApplication *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [self new]; });
    return s;
}
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
- (NSInteger)recordPermission { return (NSInteger)AVAudioSession.sharedInstance.recordPermission; }
+ (void)requestRecordPermissionWithCompletionHandler:(void (^)(BOOL))response {
    [AVAudioSession.sharedInstance requestRecordPermission:^(BOOL granted) { if (response) response(granted); }];
}
#pragma clang diagnostic pop
- (BOOL)isInputMuted { return NO; }
- (BOOL)setInputMuted:(BOOL)muted error:(NSError **)error {
    if (error) *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:-50 userInfo:@{NSLocalizedDescriptionKey: @"Input mute is not available on iOS 16"}];
    return NO;
}
@end

#pragma mark - Capture rotation (videoRotationAngle <-> videoOrientation)

static AVCaptureVideoOrientation zr_orientation_for_angle(CGFloat a) {
    long d = lround(fmod(fmod(a, 360) + 360, 360));
    return d == 90 ? AVCaptureVideoOrientationPortrait : d == 180 ? AVCaptureVideoOrientationLandscapeLeft
         : d == 270 ? AVCaptureVideoOrientationPortraitUpsideDown : AVCaptureVideoOrientationLandscapeRight;
}
static CGFloat zr_angle_for_orientation(AVCaptureVideoOrientation o) {
    switch (o) {
        case AVCaptureVideoOrientationPortrait: return 90;
        case AVCaptureVideoOrientationLandscapeLeft: return 180;
        case AVCaptureVideoOrientationPortraitUpsideDown: return 270;
        default: return 0;
    }
}
static BOOL zr_isAngleSupported(AVCaptureConnection *self, SEL _cmd, CGFloat a) {
    long d = lround(fmod(fmod(a, 360) + 360, 360));
    return self.supportsVideoOrientation && (d % 90 == 0);
}
static CGFloat zr_videoRotationAngle(AVCaptureConnection *self, SEL _cmd) { return zr_angle_for_orientation(self.videoOrientation); }
static void zr_setVideoRotationAngle(AVCaptureConnection *self, SEL _cmd, CGFloat a) {
    if (self.supportsVideoOrientation) self.videoOrientation = zr_orientation_for_angle(a);
}

ZR_CLASS(AVCaptureDeviceRotationCoordinator)
@interface ZRCaptureDeviceRotationCoordinator : ZRCompatObject
@property (nonatomic, weak, readonly) AVCaptureDevice *device;
@property (nonatomic, weak, readonly) CALayer *previewLayer;
@property (nonatomic, readonly) CGFloat videoRotationAngleForHorizonLevelPreview;
@property (nonatomic, readonly) CGFloat videoRotationAngleForHorizonLevelCapture;
@end
@implementation ZRCaptureDeviceRotationCoordinator
- (instancetype)initWithDevice:(AVCaptureDevice *)device previewLayer:(CALayer *)layer {
    if ((self = [super init])) {
        _device = device; _previewLayer = layer;
        dispatch_async(dispatch_get_main_queue(), ^{
            [UIDevice.currentDevice beginGeneratingDeviceOrientationNotifications];
            [self zr_update];
            [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(zr_update)
                                                       name:UIDeviceOrientationDidChangeNotification object:nil];
        });
    }
    return self;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [UIDevice.currentDevice endGeneratingDeviceOrientationNotifications];
}
- (BOOL)zr_front { return self.device.position == AVCaptureDevicePositionFront; }
- (void)zr_update {
    BOOL front = [self zr_front];
    BOOL external = self.device && self.device.position == AVCaptureDevicePositionUnspecified;
    CGFloat capture = _videoRotationAngleForHorizonLevelCapture, preview = _videoRotationAngleForHorizonLevelPreview;
    switch (UIDevice.currentDevice.orientation) {
        case UIDeviceOrientationPortrait: capture = 90; break;
        case UIDeviceOrientationPortraitUpsideDown: capture = 270; break;
        case UIDeviceOrientationLandscapeLeft: capture = front ? 180 : 0; break;
        case UIDeviceOrientationLandscapeRight: capture = front ? 0 : 180; break;
        default: break;   // face up/down/unknown: keep the last angle
    }
    UIWindowScene *scene = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:[UIWindowScene class]]) { scene = (UIWindowScene *)s; break; }
    switch (scene.interfaceOrientation) {
        case UIInterfaceOrientationPortrait: preview = 90; break;
        case UIInterfaceOrientationPortraitUpsideDown: preview = 270; break;
        case UIInterfaceOrientationLandscapeRight: preview = front ? 180 : 0; break;
        case UIInterfaceOrientationLandscapeLeft: preview = front ? 0 : 180; break;
        default: break;
    }
    if (external) capture = preview = 0;
    if (!self.previewLayer) preview = 0;
    if (capture != _videoRotationAngleForHorizonLevelCapture) {
        [self willChangeValueForKey:@"videoRotationAngleForHorizonLevelCapture"];
        _videoRotationAngleForHorizonLevelCapture = capture;
        [self didChangeValueForKey:@"videoRotationAngleForHorizonLevelCapture"];
    }
    if (preview != _videoRotationAngleForHorizonLevelPreview) {
        [self willChangeValueForKey:@"videoRotationAngleForHorizonLevelPreview"];
        _videoRotationAngleForHorizonLevelPreview = preview;
        [self didChangeValueForKey:@"videoRotationAngleForHorizonLevelPreview"];
    }
}
@end

#pragma mark - AuthenticationServices

// Passkey identities cannot be registered with the iOS 16 credential store;
// they are accepted and dropped (see replaceCredentialIdentityEntries).
ZR_CLASS(ASPasskeyCredentialIdentity)
@interface ZRPasskeyCredentialIdentity : ZRCompatObject <NSCopying, NSSecureCoding>
@property (nonatomic, copy) NSString *relyingPartyIdentifier, *userName, *recordIdentifier;
@property (nonatomic, copy) NSData *credentialID, *userHandle;
@property (nonatomic) NSInteger rank;
@end
@implementation ZRPasskeyCredentialIdentity
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithRelyingPartyIdentifier:(NSString *)rp userName:(NSString *)u credentialID:(NSData *)c userHandle:(NSData *)h recordIdentifier:(NSString *)r {
    if ((self = [super init])) { _relyingPartyIdentifier = [rp copy]; _userName = [u copy]; _credentialID = [c copy]; _userHandle = [h copy]; _recordIdentifier = [r copy]; }
    return self;
}
+ (instancetype)identityWithRelyingPartyIdentifier:(NSString *)rp userName:(NSString *)u credentialID:(NSData *)c userHandle:(NSData *)h recordIdentifier:(NSString *)r {
    return [[self alloc] initWithRelyingPartyIdentifier:rp userName:u credentialID:c userHandle:h recordIdentifier:r];
}
- (ASCredentialServiceIdentifier *)serviceIdentifier {
    return [[ASCredentialServiceIdentifier alloc] initWithIdentifier:_relyingPartyIdentifier type:ASCredentialServiceIdentifierTypeDomain];
}
- (NSString *)user { return _userName; }
- (id)copyWithZone:(NSZone *)z { ZRPasskeyCredentialIdentity *i = [[self class] identityWithRelyingPartyIdentifier:_relyingPartyIdentifier userName:_userName credentialID:_credentialID userHandle:_userHandle recordIdentifier:_recordIdentifier]; i.rank = _rank; return i; }
- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeObject:_relyingPartyIdentifier forKey:@"rp"]; [c encodeObject:_userName forKey:@"u"]; [c encodeObject:_credentialID forKey:@"c"];
    [c encodeObject:_userHandle forKey:@"h"]; [c encodeObject:_recordIdentifier forKey:@"r"]; [c encodeInteger:_rank forKey:@"rank"];
}
- (instancetype)initWithCoder:(NSCoder *)c {
    self = [self initWithRelyingPartyIdentifier:[c decodeObjectOfClass:NSString.class forKey:@"rp"] userName:[c decodeObjectOfClass:NSString.class forKey:@"u"]
                                   credentialID:[c decodeObjectOfClass:NSData.class forKey:@"c"] userHandle:[c decodeObjectOfClass:NSData.class forKey:@"h"]
                               recordIdentifier:[c decodeObjectOfClass:NSString.class forKey:@"r"]];
    _rank = [c decodeIntegerForKey:@"rank"];
    return self;
}
@end

static NSError *zr_unsupported(NSString *what) {
    return [NSError errorWithDomain:ASExtensionErrorDomain code:ASExtensionErrorCodeFailed
                           userInfo:@{NSLocalizedDescriptionKey: [what stringByAppendingString:@" is not available on iOS 16"]}];
}

ZR_CLASS(ASSettingsHelper)
@interface ZRSettingsHelper : ZRCompatObject
@end
@implementation ZRSettingsHelper
+ (void)openCredentialProviderAppSettingsWithCompletionHandler:(void (^)(NSError *))h {
    dispatch_async(dispatch_get_main_queue(), ^{ if (h) h(zr_unsupported(@"Opening credential provider settings")); });
}
+ (void)openVerificationCodeAppSettingsWithCompletionHandler:(void (^)(NSError *))h {
    dispatch_async(dispatch_get_main_queue(), ^{ if (h) h(zr_unsupported(@"Opening verification code settings")); });
}
+ (void)requestToTurnOnCredentialProviderExtensionWithCompletionHandler:(void (^)(BOOL))h {
    dispatch_async(dispatch_get_main_queue(), ^{ if (h) h(NO); });
}
@end

// iOS 17 replaceCredentialIdentityEntries: -> iOS 12 replaceCredentialIdentitiesWithIdentities:
// with the password identities only.
static void zr_replaceEntries(ASCredentialIdentityStore *self, SEL _cmd, NSArray *entries, void (^completion)(BOOL, NSError *)) {
    NSMutableArray *passwords = [NSMutableArray new];
    for (id e in entries) if ([e isKindOfClass:[ASPasswordCredentialIdentity class]]) [passwords addObject:e];
    if (passwords.count < entries.count) zr_note_once(@"passkey credential identities are not stored on iOS 16");
    [self replaceCredentialIdentitiesWithIdentities:passwords completion:completion];
}

#pragma mark - EventKit

static void zr_requestWriteOnlyEvents(EKEventStore *self, SEL _cmd, void (^completion)(BOOL, NSError *)) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    [self requestAccessToEntityType:EKEntityTypeEvent completion:completion];
#pragma clang diagnostic pop
}
static void zr_requestFullAccessEvents(EKEventStore *self, SEL _cmd, void (^completion)(BOOL, NSError *)) { zr_requestWriteOnlyEvents(self, _cmd, completion); }

#pragma mark - CoreML / Accessibility / Network

ZR_CLASS(MLNeuralEngineComputeDevice)
@interface ZRNeuralEngineComputeDevice : ZRCompatObject
@end
@implementation ZRNeuralEngineComputeDevice
- (NSInteger)totalCoreCount { return 0; }
@end

// iOS 16 has no compute-device enumeration; an empty list makes callers keep
// MLModelConfiguration's default compute units.
ZR_EXPORT NSArray *MLAllComputeDevices(void) { return @[]; }

ZR_EXPORT BOOL AXAssistiveAccessEnabled(void) { return NO; }   // Assistive Access does not exist on iOS 16

// Proxy configurations (iOS 17) cannot be applied on iOS 16: creation returns
// NULL and the add functions ignore NULL, so callers proceed without a proxy.
ZR_EXPORT nw_proxy_config_t nw_proxy_config_create_http_connect(nw_endpoint_t endpoint, nw_protocol_options_t tls) {
    zr_note_once(@"nw_proxy_config_create_http_connect: proxies are not available on iOS 16");
    return NULL;
}
ZR_EXPORT void nw_proxy_config_add_match_domain(nw_proxy_config_t config, const char *domain) {}
ZR_EXPORT void nw_proxy_config_add_excluded_domain(nw_proxy_config_t config, const char *domain) {}

__attribute__((constructor)) static void zr_install_media_auth(void) {
    @autoreleasepool {
        Class conn = [AVCaptureConnection class];
        zr_add_if_missing(conn, @selector(isVideoRotationAngleSupported:), (IMP)zr_isAngleSupported, "B@:d");
        zr_add_if_missing(conn, @selector(videoRotationAngle), (IMP)zr_videoRotationAngle, "d@:");
        zr_add_if_missing(conn, @selector(setVideoRotationAngle:), (IMP)zr_setVideoRotationAngle, "v@:d");
        zr_add_if_missing([ASCredentialIdentityStore class], @selector(replaceCredentialIdentityEntries:completion:), (IMP)zr_replaceEntries, "v@:@@?");
        zr_add_if_missing([EKEventStore class], @selector(requestWriteOnlyAccessToEventsWithCompletion:), (IMP)zr_requestWriteOnlyEvents, "v@:@?");
        zr_add_if_missing([EKEventStore class], @selector(requestFullAccessToEventsWithCompletion:), (IMP)zr_requestFullAccessEvents, "v@:@?");
    }
}
