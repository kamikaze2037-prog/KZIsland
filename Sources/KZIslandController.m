#import "KZIslandController.h"
#import "KZIslandHeaders.h"
#import "KZIslandPrefs.h"
#import "KZIslandWindow.h"
#import "KZIslandPillView.h"
#import <dlfcn.h>
#import <objc/message.h>
#import <AudioToolbox/AudioToolbox.h>

typedef void (*KZMRRegisterFn)(dispatch_queue_t);
typedef void (*KZMRGetInfoFn)(dispatch_queue_t, void (^)(CFDictionaryRef));
typedef void (*KZMRGetInfoOptFn)(CFTypeRef origin, Boolean includeArtwork, dispatch_queue_t queue, void (^)(CFDictionaryRef));
typedef CFTypeRef (*KZMRGetLocalOriginFn)(void);
typedef void (*KZMRGetArtworkFn)(CFTypeRef origin, dispatch_queue_t queue, void (^)(id artwork));
typedef void (*KZMRGetPlayingFn)(dispatch_queue_t, void (^)(Boolean));
typedef void (*KZMRSetElapsedFn)(double);
typedef Boolean (*KZMRSendCommandFn)(int, id);

static KZMRRegisterFn fn_MRRegister = NULL;
static KZMRGetInfoFn fn_MRGetInfo = NULL;
static KZMRGetInfoOptFn fn_MRGetInfoOpt = NULL;
static KZMRGetLocalOriginFn fn_MRGetLocalOrigin = NULL;
static KZMRGetArtworkFn fn_MRGetArtwork = NULL;
static KZMRGetPlayingFn fn_MRGetPlaying = NULL;
static KZMRSetElapsedFn fn_MRSetElapsed = NULL;
static KZMRSendCommandFn fn_MRSendCommand = NULL;
static CFStringRef sym_MRArtworkDataKey = NULL;
static CFStringRef sym_MRTitleKey = NULL;
static CFStringRef sym_MRArtistKey = NULL;
static CFStringRef sym_MRDurationKey = NULL;
static CFStringRef sym_MRElapsedKey = NULL;
static CFStringRef sym_MRTimestampKey = NULL;
static CFStringRef sym_MRRateKey = NULL;

static const int kKZMRTogglePlayPause = 2;
static const int kKZMRNextTrack = 4;
static const int kKZMRPreviousTrack = 5;

static void KZLoadMediaRemote(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (handle) {
            fn_MRRegister = (KZMRRegisterFn)dlsym(handle, "MRMediaRemoteRegisterForNowPlayingNotifications");
            fn_MRGetInfo = (KZMRGetInfoFn)dlsym(handle, "MRMediaRemoteGetNowPlayingInfo");
            fn_MRGetInfoOpt = (KZMRGetInfoOptFn)dlsym(handle, "MRMediaRemoteGetNowPlayingInfoWithOptionalArtwork");
            fn_MRGetLocalOrigin = (KZMRGetLocalOriginFn)dlsym(handle, "MRMediaRemoteGetLocalOrigin");
            fn_MRGetArtwork = (KZMRGetArtworkFn)dlsym(handle, "MRMediaRemoteGetNowPlayingArtwork");
            fn_MRGetPlaying = (KZMRGetPlayingFn)dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
            fn_MRSetElapsed = (KZMRSetElapsedFn)dlsym(handle, "MRMediaRemoteSetElapsedTime");
            fn_MRSendCommand = (KZMRSendCommandFn)dlsym(handle, "MRMediaRemoteSendCommand");

            CFStringRef *p;
            if ((p = (CFStringRef *)dlsym(handle, "kMRMediaRemoteNowPlayingInfoArtworkData"))) sym_MRArtworkDataKey = *p;
            if ((p = (CFStringRef *)dlsym(handle, "kMRMediaRemoteNowPlayingInfoTitle"))) sym_MRTitleKey = *p;
            if ((p = (CFStringRef *)dlsym(handle, "kMRMediaRemoteNowPlayingInfoArtist"))) sym_MRArtistKey = *p;
            if ((p = (CFStringRef *)dlsym(handle, "kMRMediaRemoteNowPlayingInfoDuration"))) sym_MRDurationKey = *p;
            if ((p = (CFStringRef *)dlsym(handle, "kMRMediaRemoteNowPlayingInfoElapsedTime"))) sym_MRElapsedKey = *p;
            if ((p = (CFStringRef *)dlsym(handle, "kMRMediaRemoteNowPlayingInfoTimestamp"))) sym_MRTimestampKey = *p;
            if ((p = (CFStringRef *)dlsym(handle, "kMRMediaRemoteNowPlayingInfoPlaybackRate"))) sym_MRRateKey = *p;
        }
    });
}

static id KZMRInfoValue(NSDictionary *info, CFStringRef symKey, NSString *fallbackKey) {
    if (!info || ![info isKindOfClass:[NSDictionary class]]) return nil;
    if (symKey) {
        id v = info[(__bridge NSString *)symKey];
        if (v) return v;
    }
    return info[fallbackKey];
}

static BOOL KZDataLooksLikeImage(NSData *data) {
    if (!data || ![data isKindOfClass:[NSData class]] || data.length < 128) return NO;
    const unsigned char *b = (const unsigned char *)data.bytes;
    if (!b) return NO;
    // JPEG (FF D8 FF), PNG (89 50 4E 47), WebP (RIFF....WEBP), GIF (47 49 46)
    if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return YES;
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return YES;
    if (b[0] == 'R' && b[1] == 'I' && b[2] == 'F' && b[3] == 'F') return YES;
    if (b[0] == 'G' && b[1] == 'I' && b[2] == 'F') return YES;
    return NO;
}

static UIImage *KZExtractArtworkFromInfo(NSDictionary *info) {
    if (!info || ![info isKindOfClass:[NSDictionary class]]) return nil;
    @try {
        NSDictionary *snapshot = [info copy];
        id raw = KZMRInfoValue(snapshot, sym_MRArtworkDataKey, @"kMRMediaRemoteNowPlayingInfoArtworkData");
        if ([raw isKindOfClass:[NSData class]] && ((NSData *)raw).length > 0) {
            UIImage *img = [UIImage imageWithData:(NSData *)raw];
            if (img) return img;
        } else if ([raw isKindOfClass:[UIImage class]]) {
            return (UIImage *)raw;
        }

        NSArray *altKeys = @[@"artworkData", @"kMRMediaRemoteNowPlayingInfoArtworkImage", @"artwork", @"MPMediaItemPropertyArtwork"];
        for (NSString *k in altKeys) {
            id v = snapshot[k];
            if (!v) continue;
            if ([v isKindOfClass:[NSData class]] && ((NSData *)v).length > 0) {
                UIImage *img = [UIImage imageWithData:(NSData *)v];
                if (img) return img;
            } else if ([v isKindOfClass:[UIImage class]]) {
                return (UIImage *)v;
            } else {
                NSString *clsName = NSStringFromClass([v class]);
                if ([clsName containsString:@"Artwork"] && [v respondsToSelector:@selector(imageWithSize:)]) {
                    UIImage *(*imgFn)(id, SEL, CGSize) = (UIImage *(*)(id, SEL, CGSize))objc_msgSend;
                    UIImage *img = imgFn(v, @selector(imageWithSize:), CGSizeMake(240, 240));
                    if (img && [img isKindOfClass:[UIImage class]]) return img;
                }
            }
        }

        // Last resort: scan any NSData/UIImage value in dict snapshot (handles custom 3rd-party artwork keys)
        for (id key in snapshot) {
            id val = snapshot[key];
            if ([val isKindOfClass:[UIImage class]]) return (UIImage *)val;
            if ([val isKindOfClass:[NSData class]] && KZDataLooksLikeImage((NSData *)val)) {
                UIImage *img = [UIImage imageWithData:(NSData *)val];
                if (img) return img;
            }
        }
    } @catch (__unused NSException *e) {
        return nil;
    }
    return nil;
}

static NSString *KZFormatCallTime(NSTimeInterval seconds) {
    if (!isfinite(seconds) || seconds < 0) seconds = 0;
    NSInteger s = (NSInteger)floor(seconds);
    return [NSString stringWithFormat:@"%02ld:%02ld", (long)(s / 60), (long)(s % 60)];
}

static AVSystemController *KZSharedAVSystemController(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dlopen("/System/Library/PrivateFrameworks/MediaExperience.framework/MediaExperience", RTLD_LAZY);
        dlopen("/System/Library/PrivateFrameworks/Celestial.framework/Celestial", RTLD_LAZY);
    });
    Class cls = NSClassFromString(@"AVSystemController");
    if (cls && [cls respondsToSelector:@selector(sharedAVSystemController)]) {
        return (AVSystemController *)[cls sharedAVSystemController];
    }
    return nil;
}

@interface KZIslandController () <KZIslandPillViewDelegate, UIGestureRecognizerDelegate>

@property (nonatomic, strong) KZIslandWindow *window;
@property (nonatomic, strong) KZIslandRootViewController *rootVC;
@property (nonatomic, strong) UIButton *dismissBackdrop;
@property (nonatomic, strong) KZIslandPillView *pillView;

// Iconic iOS Dynamic Island Split Bubble for simultaneous secondary live activity
@property (nonatomic, strong) UIButton *splitBubbleButton;
@property (nonatomic, assign) NSInteger splitBubbleKind; // 0=none, 1=flash, 2=timer, 3=rec

// Standalone Virtual Camera Bubble floating right beside the clock pill in Pill / DualHole modes
@property (nonatomic, strong) UIView *cameraBubbleView;
@property (nonatomic, strong) UIView *cameraTintView;
@property (nonatomic, strong) UIView *cameraLensView;
@property (nonatomic, strong) UIView *cameraGlintView;
@property (nonatomic, strong) UIView *cameraSecondLensView;

@property (nonatomic, strong) NSTimer *tickTimer;
@property (nonatomic, strong) NSTimer *noticeDismissTimer;
@property (nonatomic, strong) NSDateFormatter *clockFormatter;

@property (nonatomic, assign) BOOL started;
@property (nonatomic, assign) NSTimeInterval launchTime;
@property (nonatomic, assign) KZIslandMode overlayCardMode; // Idle = none; ExpandedMusic / FlashlightCard / TimerExpanded / QuickActions
@property (nonatomic, assign) BOOL isTempDismissed;
@property (nonatomic, assign) BOOL isLocked;
@property (nonatomic, assign) BOOL isLandscape;
@property (nonatomic, assign) BOOL bannerActive;
@property (nonatomic, assign) NSTimeInterval bannerLastEventTime;
@property (nonatomic, weak) id bannerManagerRef;
@property (nonatomic, strong) NSHashTable *activeBanners;

@property (nonatomic, assign) BOOL hasMedia;
@property (nonatomic, assign) BOOL isPlaying;
@property (nonatomic, assign) BOOL deferredMediaRefreshPending;
@property (nonatomic, copy) NSString *mediaTitle;
@property (nonatomic, copy) NSString *mediaArtist;
@property (nonatomic, strong) UIImage *mediaArtwork;
@property (nonatomic, assign) NSTimeInterval mediaDuration;
@property (nonatomic, assign) NSTimeInterval mediaBaseElapsed;
@property (nonatomic, strong) NSDate *mediaTimestamp;
@property (nonatomic, copy) NSString *currentAudioRouteName;
@property (nonatomic, assign) NSTimeInterval lastMediaTapTime;

@property (nonatomic, assign) UIDeviceBatteryState lastBatteryState;
@property (nonatomic, assign) NSInteger lastBatteryWarningLevel;
@property (nonatomic, assign) BOOL lastLowPowerMode;
@property (nonatomic, assign) BOOL lastMuted;
@property (nonatomic, assign) NSUInteger flashlightLevel;
@property (nonatomic, assign) BOOL screenRecording;
@property (nonatomic, assign) BOOL hasActiveCall;
@property (nonatomic, copy) NSString *activeCallName;
@property (nonatomic, assign) NSTimeInterval activeCallDuration;
@property (nonatomic, assign) BOOL hasIncomingCall;
@property (nonatomic, strong) TUCall *incomingCallObj;
@property (nonatomic, copy) NSString *incomingCallName;

// Built-in Live Timer
@property (nonatomic, assign) BOOL timerRunning;
@property (nonatomic, assign) BOOL timerPaused;
@property (nonatomic, assign) NSTimeInterval timerTotal;
@property (nonatomic, assign) NSTimeInterval timerRemaining;

@property (nonatomic, assign) BOOL showingTransient;
@property (nonatomic, assign) KZIslandMode transientMode;
@property (nonatomic, assign) NSTimeInterval lastRingerEventTime;
@property (nonatomic, assign) NSTimeInterval lastFlashlightDragTime;
@property (nonatomic, assign) NSTimeInterval lastUnlockTime;
@property (nonatomic, assign) NSTimeInterval lastTouchIDNoticeTime;
@property (nonatomic, assign) BOOL isApplyingFlashlightCommand;
@property (nonatomic, assign) BOOL deviceWasUnauthenticated;
@property (nonatomic, assign) BOOL isTakingOwnScreenshot;
@property (nonatomic, assign) BOOL hasRealArtwork;
@property (nonatomic, copy) NSString *lastArtworkTrackKey;
@property (nonatomic, assign) NSInteger artworkRetryCount;
@property (nonatomic, assign) CGSize lastCapturedArtworkSize;
@property (nonatomic, assign) uintptr_t lastCapturedCGImageAddr;
@property (nonatomic, strong) UITapGestureRecognizer *singleTapGR;
@property (nonatomic, strong) UITapGestureRecognizer *doubleTapGR;
@property (nonatomic, strong) UISwipeGestureRecognizer *swipeLeftGR;
@property (nonatomic, strong) UISwipeGestureRecognizer *swipeRightGR;
@property (nonatomic, strong) UISwipeGestureRecognizer *swipeUpGR;
@property (nonatomic, strong) UIPanGestureRecognizer *quickDismissPanGR;
@property (nonatomic, strong) dispatch_queue_t artworkQueue;
@property (nonatomic, assign) BOOL artworkFetchInFlight;
@property (nonatomic, strong) id mrNowPlayingController;
@property (nonatomic, copy) NSString *lastFetchedArtworkIdentifier;
@property (nonatomic, assign) NSTimeInterval lastNPControllerPollTime;
@property (nonatomic, assign) float lastVolume;
@property (nonatomic, assign) BOOL hasRecordedVolume;
@property (nonatomic, assign) float lastBrightness;
@property (nonatomic, assign) BOOL hasRecordedBrightness;
@property (nonatomic, assign) NSInteger lastPasteboardCount;
@property (nonatomic, assign) BOOL volumeKVOAdded;

@end

@implementation KZIslandController

+ (instancetype)sharedInstance {
    static KZIslandController *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[KZIslandController alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _clockFormatter = [[NSDateFormatter alloc] init];
        _clockFormatter.dateFormat = @"HH:mm";
        _lastBatteryState = UIDeviceBatteryStateUnknown;
        _lastBatteryWarningLevel = 100;
        _lastVolume = 0.5f;
        _overlayCardMode = KZIslandModeIdle;
        _artworkQueue = dispatch_queue_create("com.kz.kzisland.artwork", DISPATCH_QUEUE_SERIAL);
        _activeBanners = [NSHashTable weakObjectsHashTable];
    }
    return self;
}

#pragma mark - Lifecycle

- (void)startIfNeeded {
    if (self.started) return;
    self.started = YES;
    self.launchTime = CACurrentMediaTime();

    dispatch_async(dispatch_get_main_queue(), ^{
        [self.noticeDismissTimer invalidate];
        self.noticeDismissTimer = nil;
        self.showingTransient = NO;
        self.overlayCardMode = KZIslandModeIdle;

        [self setupWindow];
        [self setupGestures];
        [self registerObservers];
        [self refreshSystemStates];
        [self updateClock];
        [self refreshAudioRouteName];
        [self refreshMediaInfo];
        [self updatePresentationAnimated:NO];
        [self startTickTimer];
    });
}

- (UIWindowScene *)findActiveWindowScene {
    if (@available(iOS 13.0, *)) {
        UIWindowScene *fallback = nil;
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                UIWindowScene *ws = (UIWindowScene *)scene;
                if (!fallback) fallback = ws;
                if (ws.activationState == UISceneActivationStateForegroundActive) return ws;
            }
        }
        return fallback;
    }
    return nil;
}

- (void)setupWindow {
    UIWindowScene *scene = [self findActiveWindowScene];
    self.window = scene ? [[KZIslandWindow alloc] initWithWindowScene:scene]
                        : [[KZIslandWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];

    self.window.frame = [UIScreen mainScreen].bounds;
    self.window.backgroundColor = [UIColor clearColor];
    self.window.hidden = YES;
    // Stay reliably above Lock Screen CoverSheet on iOS 15.8.8
    self.window.windowLevel = UIWindowLevelAlert + 500.0;
    self.window.passThroughEnabled = YES;

    self.rootVC = [[KZIslandRootViewController alloc] init];
    self.window.rootViewController = self.rootVC;

    self.dismissBackdrop = [UIButton buttonWithType:UIButtonTypeCustom];
    self.dismissBackdrop.frame = self.rootVC.view.bounds;
    self.dismissBackdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.dismissBackdrop.backgroundColor = [UIColor clearColor];
    self.dismissBackdrop.hidden = YES;
    [self.dismissBackdrop addTarget:self action:@selector(handleBackdropTap) forControlEvents:UIControlEventTouchUpInside];
    [self.rootVC.view addSubview:self.dismissBackdrop];

    CGFloat containerW = CGRectGetWidth(self.window.bounds);
    if (containerW < 10.0) containerW = CGRectGetWidth([UIScreen mainScreen].bounds);
    self.pillView = [[KZIslandPillView alloc] initWithFrame:CGRectMake((containerW - 96.0) * 0.5, 4.0, 96.0, 22.0)];
    self.pillView.delegate = self;
    CGSize idleSize = [self.pillView desiredSizeForMode:KZIslandModeIdle containerWidth:containerW];
    self.pillView.frame = CGRectMake((containerW - idleSize.width) * 0.5, [KZIslandPrefs sharedPrefs].offsetY, idleSize.width, idleSize.height);
    [self.rootVC.view addSubview:self.pillView];

    self.splitBubbleButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.splitBubbleButton.backgroundColor = [UIColor colorWithWhite:0.05 alpha:0.92];
    self.splitBubbleButton.layer.borderWidth = 0.7;
    self.splitBubbleButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.20].CGColor;
    self.splitBubbleButton.clipsToBounds = YES;
    self.splitBubbleButton.hidden = YES;
    [self.splitBubbleButton addTarget:self action:@selector(handleSplitBubbleTap) forControlEvents:UIControlEventTouchUpInside];
    [self.rootVC.view addSubview:self.splitBubbleButton];

    // Standalone Virtual Camera Dot floating beside the clock pill in Idle mode
    self.cameraBubbleView = [[UIView alloc] initWithFrame:CGRectMake(242.0, 2.0, 23.0, 23.0)];
    self.cameraBubbleView.clipsToBounds = YES;
    self.cameraBubbleView.layer.cornerCurve = kCACornerCurveContinuous;
    self.cameraBubbleView.userInteractionEnabled = NO;

    self.cameraTintView = [[UIView alloc] init];
    self.cameraTintView.userInteractionEnabled = NO;
    [self.cameraBubbleView addSubview:self.cameraTintView];

    self.cameraLensView = [[UIView alloc] init];
    self.cameraLensView.userInteractionEnabled = NO;
    self.cameraLensView.layer.borderWidth = 0.85;
    [self.cameraBubbleView addSubview:self.cameraLensView];

    self.cameraGlintView = [[UIView alloc] init];
    self.cameraGlintView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.55];
    self.cameraGlintView.userInteractionEnabled = NO;
    [self.cameraLensView addSubview:self.cameraGlintView];

    self.cameraSecondLensView = [[UIView alloc] init];
    self.cameraSecondLensView.userInteractionEnabled = NO;
    self.cameraSecondLensView.layer.borderWidth = 0.6;
    self.cameraSecondLensView.hidden = YES;
    [self.cameraBubbleView addSubview:self.cameraSecondLensView];

    [self.rootVC.view addSubview:self.cameraBubbleView];
    [self applyCameraBubbleStyle];

    self.window.interactiveView = self.pillView;
    self.window.hidden = NO;
}

- (void)setupGestures {
    self.doubleTapGR = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleDoubleTap)];
    self.doubleTapGR.numberOfTapsRequired = 2;
    self.doubleTapGR.delegate = self;
    [self.pillView addGestureRecognizer:self.doubleTapGR];

    self.singleTapGR = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleSingleTap)];
    self.singleTapGR.numberOfTapsRequired = 1;
    self.singleTapGR.delegate = self;
    [self.pillView addGestureRecognizer:self.singleTapGR];

    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
    longPress.minimumPressDuration = 0.45;
    longPress.delegate = self;
    [self.pillView addGestureRecognizer:longPress];

    self.swipeLeftGR = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(handleSwipeLeft)];
    self.swipeLeftGR.direction = UISwipeGestureRecognizerDirectionLeft;
    self.swipeLeftGR.delegate = self;
    [self.pillView addGestureRecognizer:self.swipeLeftGR];

    self.swipeRightGR = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(handleSwipeRight)];
    self.swipeRightGR.direction = UISwipeGestureRecognizerDirectionRight;
    self.swipeRightGR.delegate = self;
    [self.pillView addGestureRecognizer:self.swipeRightGR];

    self.swipeUpGR = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(handleSwipeUp)];
    self.swipeUpGR.direction = UISwipeGestureRecognizerDirectionUp;
    self.swipeUpGR.cancelsTouchesInView = YES;
    self.swipeUpGR.delegate = self;
    [self.pillView addGestureRecognizer:self.swipeUpGR];

    self.quickDismissPanGR = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleQuickDismissPan:)];
    self.quickDismissPanGR.cancelsTouchesInView = YES;
    self.quickDismissPanGR.maximumNumberOfTouches = 1;
    self.quickDismissPanGR.delegate = self;
    [self.pillView addGestureRecognizer:self.quickDismissPanGR];
}

- (BOOL)supportsCardPanDismiss {
    return self.overlayCardMode == KZIslandModeQuickActions
        || self.overlayCardMode == KZIslandModeExpandedMusic
        || self.overlayCardMode == KZIslandModeTimerExpanded;
}

- (BOOL)touchIsInsideProgressBar:(UITouch *)touch {
    Class pbCls = NSClassFromString(@"KZIslandProgressBar");
    if (!pbCls) return NO;
    UIView *v = touch.view;
    while (v && v != self.pillView) {
        if ([v isKindOfClass:pbCls]) return YES;
        v = v.superview;
    }
    return NO;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRequireFailureOfGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    if (gestureRecognizer == self.singleTapGR && otherGestureRecognizer == self.doubleTapGR) {
        KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];
        if (p.doubleTapAction == KZIslandGestureActionNone) return NO;
        // ZERO-delay expand when tapping the compact music pill!
        if (self.pillView.currentMode == KZIslandModeCompactMusic &&
            p.singleTapAction == KZIslandGestureActionExpandCollapse) {
            return NO;
        }
        return YES;
    }
    return NO;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    // 1) Never let any pill gesture steal touches on the Flashlight brightness card!
    if (self.overlayCardMode == KZIslandModeFlashlightCard) {
        return NO;
    }

    // 2) Allow effortless upward dismiss gestures across Quick Actions, Expanded Music, and Timer cards
    //    (except directly on KZIslandProgressBar so scrubbing stays smooth!).
    if (gestureRecognizer == self.quickDismissPanGR) {
        if (![self supportsCardPanDismiss]) return NO;
        return ![self touchIsInsideProgressBar:touch];
    }
    if (gestureRecognizer == self.swipeUpGR && [self supportsCardPanDismiss]) {
        return ![self touchIsInsideProgressBar:touch];
    }

    // 3) Never intercept taps/longPress/left-right swipes on buttons / progress bar -> ZERO tap delay!
    UIView *v = touch.view;
    while (v && v != self.pillView) {
        if ([v isKindOfClass:[UIControl class]]) {
            return NO;
        }
        v = v.superview;
    }
    return YES;
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if (gestureRecognizer == self.quickDismissPanGR) {
        if (![self supportsCardPanDismiss]) return NO;
        CGPoint vel = [self.quickDismissPanGR velocityInView:self.pillView];
        return (vel.y < -55.0 && fabs(vel.y) > fabs(vel.x) * 1.10);
    }
    return YES;
}

- (void)handleQuickDismissPan:(UIPanGestureRecognizer *)gr {
    if (![self supportsCardPanDismiss]) return;
    if (![KZIslandPrefs sharedPrefs].swipeUpDismissEnabled) return;
    if (gr.state == UIGestureRecognizerStateBegan) {
        CGPoint t = [gr translationInView:self.pillView];
        CGPoint v = [gr velocityInView:self.pillView];
        if (t.y < -10.0 || v.y < -110.0) {
            [self triggerHapticLight];
            self.overlayCardMode = KZIslandModeIdle;
            [self updatePresentationAnimated:YES];
        }
    } else if (gr.state == UIGestureRecognizerStateChanged) {
        CGPoint t = [gr translationInView:self.pillView];
        if (t.y < -14.0) {
            [self triggerHapticLight];
            self.overlayCardMode = KZIslandModeIdle;
            [self updatePresentationAnimated:YES];
            gr.enabled = NO;
            gr.enabled = YES;
        }
    }
}

- (void)registerObservers {
    KZLoadMediaRemote();
    if (fn_MRRegister) fn_MRRegister(dispatch_get_main_queue());
    [self startNowPlayingControllerIfNeeded];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];

    [nc addObserver:self selector:@selector(handleMediaInfoDidChange)
               name:@"kMRMediaRemoteNowPlayingInfoDidChangeNotification" object:nil];
    [nc addObserver:self selector:@selector(handleMediaInfoDidChange)
               name:@"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification" object:nil];
    [nc addObserver:self selector:@selector(handleMediaInfoDidChange)
               name:@"kMRMediaRemoteNowPlayingApplicationDidChangeNotification" object:nil];
    [nc addObserver:self selector:@selector(handleArtworkDidChange)
               name:@"kMRMediaRemoteNowPlayingInfoArtworkDidChangeNotification" object:nil];

    [UIDevice currentDevice].batteryMonitoringEnabled = YES;
    self.lastBatteryState = [UIDevice currentDevice].batteryState;
    [nc addObserver:self selector:@selector(handleBatteryStateChanged)
               name:UIDeviceBatteryStateDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(handleBatteryLevelChanged)
               name:UIDeviceBatteryLevelDidChangeNotification object:nil];

    self.lastLowPowerMode = [NSProcessInfo processInfo].lowPowerModeEnabled;
    [nc addObserver:self selector:@selector(handleLowPowerModeChanged)
               name:NSProcessInfoPowerStateDidChangeNotification object:nil];

    [nc addObserver:self selector:@selector(handleAudioRouteChanged:)
               name:AVAudioSessionRouteChangeNotification object:nil];

    [nc addObserver:self selector:@selector(handleScreenCaptureChanged)
               name:UIScreenCapturedDidChangeNotification object:nil];

    // CRITICAL FIX for Volume HUD on iOS 15.8.8:
    // 1) Explicitly subscribe on AVSystemController
    AVSystemController *avsc = KZSharedAVSystemController();
    if (avsc && [avsc respondsToSelector:@selector(setAttribute:forKey:error:)]) {
        NSArray *attrs = @[@"AVSystemController_SystemVolumeDidChangeNotification"];
        [avsc setAttribute:attrs forKey:@"AVSystemController_SubscribeToNotificationsAttribute" error:nil];
    }
    [nc addObserver:self selector:@selector(handleVolumeNotification:)
               name:@"AVSystemController_SystemVolumeDidChangeNotification" object:nil];

    // 2) Public KVO fallback on AVAudioSession outputVolume
    if (!self.volumeKVOAdded) {
        self.volumeKVOAdded = YES;
        @try {
            [[AVAudioSession sharedInstance] addObserver:self
                                              forKeyPath:@"outputVolume"
                                                 options:NSKeyValueObservingOptionNew
                                                 context:nil];
        } @catch (__unused NSException *e) {}
    }

    // Brightness HUD
    self.lastBrightness = (float)[UIScreen mainScreen].brightness;
    self.hasRecordedBrightness = YES;
    [nc addObserver:self selector:@selector(handleBrightnessDidChange)
               name:UIScreenBrightnessDidChangeNotification object:nil];

    // Clipboard Toast
    self.lastPasteboardCount = [UIPasteboard generalPasteboard].changeCount;
    [nc addObserver:self selector:@selector(handlePasteboardChanged)
               name:UIPasteboardChangedNotification object:nil];

    [nc addObserver:self selector:@selector(handleOrientationChanged)
               name:UIApplicationDidChangeStatusBarOrientationNotification object:nil];

    [nc addObserver:self selector:@selector(handleScreenshot)
               name:UIApplicationUserDidTakeScreenshotNotification object:nil];

    [self checkOrientation];
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if ([keyPath isEqualToString:@"outputVolume"]) {
        NSNumber *val = change[NSKeyValueChangeNewKey];
        if (val) {
            [self handleHardwareVolume:val.floatValue];
        }
        return;
    }
    [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
}

- (void)refreshSystemStates {
    Class lsCls = NSClassFromString(@"SBLockScreenManager");
    if (lsCls && [lsCls respondsToSelector:@selector(sharedInstance)]) {
        SBLockScreenManager *lsm = (SBLockScreenManager *)[lsCls sharedInstance];
        if (lsm && [lsm respondsToSelector:@selector(isUILocked)]) self.isLocked = [lsm isUILocked];
    }
    self.screenRecording = [UIScreen mainScreen].isCaptured;
    self.flashlightLevel = [self currentFlashlightLevel];
    [self.pillView updateIndicatorsWithFlashlightOn:(self.flashlightLevel > 0) recording:self.screenRecording];
    [self.pillView configureFlashlightLevel:self.flashlightLevel animated:NO];
    [self checkActiveCall];
}

- (void)startTickTimer {
    [self.tickTimer invalidate];
    self.tickTimer = [NSTimer scheduledTimerWithTimeInterval:1.0
                                                      target:self
                                                    selector:@selector(handleTick)
                                                    userInfo:nil
                                                     repeats:YES];
}

- (void)handleTick {
    [self updateClock];
    [self checkActiveCall];

    if (self.bannerActive) {
        NSTimeInterval elapsed = CACurrentMediaTime() - self.bannerLastEventTime;
        BOOL managerSaysNone = NO;
        id mgr = self.bannerManagerRef;
        if (mgr && [mgr respondsToSelector:@selector(isPresentingBanner)] && elapsed > 0.6) {
            BOOL (*isPresFn)(id, SEL) = (BOOL (*)(id, SEL))objc_msgSend;
            managerSaysNone = !isPresFn(mgr, @selector(isPresentingBanner));
        }
        if (managerSaysNone || elapsed > 12.0) {
            [self.activeBanners removeAllObjects];
            self.bannerActive = NO;
            [self updatePresentationAnimated:YES];
        }
    }

    if (self.timerRunning && !self.timerPaused) {
        self.timerRemaining = MAX(0.0, self.timerRemaining - 1.0);
        [self.pillView configureTimerRemaining:self.timerRemaining total:self.timerTotal paused:NO];
        if (self.timerRemaining <= 0.0) {
            self.timerRunning = NO;
            self.timerPaused = NO;
            [self triggerHapticMedium];
            AudioServicesPlaySystemSound(1005);
            [self showNoticeSymbol:@"timer" color:[UIColor systemOrangeColor] title:@"Hết giờ!" subtitle:@"Xong"];
            if (self.overlayCardMode == KZIslandModeTimerExpanded) {
                self.overlayCardMode = KZIslandModeIdle;
            }
            [self updatePresentationAnimated:YES];
        }
    }

    if (self.isPlaying && !self.isLocked && self.mediaDuration > 0.5) {
        [self.pillView updateProgressElapsed:[self currentEstimatedElapsed] duration:self.mediaDuration];
    }
}

- (void)updateClock {
    NSString *now = [self.clockFormatter stringFromDate:[NSDate date]];
    UIDevice *dev = [UIDevice currentDevice];
    NSInteger pct = (dev.batteryLevel >= 0) ? (NSInteger)llroundf(dev.batteryLevel * 100.0f) : -1;
    BOOL charging = (dev.batteryState == UIDeviceBatteryStateCharging || dev.batteryState == UIDeviceBatteryStateFull);
    [self.pillView updateClockText:now batteryPercent:pct charging:charging];
}

#pragma mark - Preferences

- (void)reloadPreferences {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[KZIslandPrefs sharedPrefs] reload];
        self.isTempDismissed = NO;
        [self.pillView applyPreferencesAnimated:YES];
        [self applyCameraBubbleStyle];
        [self updateClock];
        [self refreshMediaInfo];
        [self updatePresentationAnimated:YES];
    });
}

#pragma mark - Standalone Virtual Camera Bubble

- (void)applyCameraBubbleStyle {
    if (!self.cameraBubbleView) return;
    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];

    self.cameraBubbleView.backgroundColor = [UIColor clearColor];
    self.cameraTintView.hidden = NO;
    self.cameraTintView.backgroundColor = [UIColor blackColor];
    self.cameraTintView.alpha = p.backgroundAlpha;
    if (p.showSubtleBorder) {
        self.cameraBubbleView.layer.borderWidth = 0.65;
        self.cameraBubbleView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
    } else {
        self.cameraBubbleView.layer.borderWidth = 0.0;
        self.cameraBubbleView.layer.borderColor = [UIColor clearColor].CGColor;
    }

    UIColor *fill = nil;
    UIColor *rim = nil;
    CGFloat glintAlpha = 0.52;
    switch (p.cameraDotColor) {
        case KZIslandCameraColorBlack:
            fill = [UIColor colorWithWhite:0.04 alpha:1.0];
            rim = [UIColor colorWithWhite:0.42 alpha:0.55];
            glintAlpha = 0.28;
            break;
        case KZIslandCameraColorBlue:
            fill = [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:1.0];
            rim = [UIColor colorWithRed:0.45 green:0.78 blue:1.0 alpha:0.75];
            glintAlpha = 0.65;
            break;
        case KZIslandCameraColorGreen:
            fill = [UIColor colorWithRed:0.19 green:0.82 blue:0.35 alpha:1.0];
            rim = [UIColor colorWithRed:0.56 green:0.95 blue:0.65 alpha:0.75];
            glintAlpha = 0.62;
            break;
        case KZIslandCameraColorAmber:
            fill = [UIColor colorWithRed:1.0 green:0.62 blue:0.04 alpha:1.0];
            rim = [UIColor colorWithRed:1.0 green:0.82 blue:0.42 alpha:0.78];
            glintAlpha = 0.60;
            break;
        case KZIslandCameraColorPurple:
            fill = [UIColor colorWithRed:0.75 green:0.35 blue:0.95 alpha:1.0];
            rim = [UIColor colorWithRed:0.88 green:0.65 blue:1.0 alpha:0.78];
            glintAlpha = 0.65;
            break;
        case KZIslandCameraColorSilver:
            fill = [UIColor colorWithRed:0.88 green:0.90 blue:0.94 alpha:1.0];
            rim = [UIColor colorWithWhite:1.0 alpha:0.85];
            glintAlpha = 0.90;
            break;
        case KZIslandCameraColorAppleNavy:
        default:
            fill = [UIColor colorWithRed:0.06 green:0.10 blue:0.22 alpha:1.0];
            rim = [UIColor colorWithRed:0.38 green:0.52 blue:0.78 alpha:0.68];
            glintAlpha = 0.52;
            break;
    }

    self.cameraLensView.backgroundColor = fill;
    self.cameraLensView.layer.borderColor = rim.CGColor;
    self.cameraGlintView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:glintAlpha];

    BOOL dualCam = (p.idleStyle == KZIslandIdleStyleDualCamera);
    self.cameraSecondLensView.hidden = !dualCam;
    self.cameraSecondLensView.backgroundColor = [UIColor colorWithWhite:0.14 alpha:1.0];
    self.cameraSecondLensView.layer.borderColor = [UIColor colorWithWhite:0.35 alpha:0.55].CGColor;
}

- (CGFloat)cameraBubbleWidthForHeight:(CGFloat)h {
    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];
    return (p.idleStyle == KZIslandIdleStyleDualCamera) ? (h + 13.0) : h;
}

- (void)layoutCameraBubbleForMode:(KZIslandMode)mode pillFrame:(CGRect)pillFrame showIdle:(BOOL)showIdle {
    if (!self.cameraBubbleView) return;
    CGFloat d = CGRectGetHeight(pillFrame);
    CGFloat camW = [self cameraBubbleWidthForHeight:d];
    CGFloat camX = CGRectGetMaxX(pillFrame) + 6.0;
    CGFloat camY = CGRectGetMinY(pillFrame);

    CGRect targetCam = CGRectMake(camX, camY, camW, d);
    self.cameraBubbleView.frame = targetCam;
    self.cameraBubbleView.layer.cornerRadius = d * 0.5;
    self.cameraTintView.frame = self.cameraBubbleView.bounds;

    BOOL dualCam = ([KZIslandPrefs sharedPrefs].idleStyle == KZIslandIdleStyleDualCamera);
    CGFloat lensSize = MAX(8.5, MIN(12.5, d * 0.48));
    CGFloat sensSize = MAX(6.0, MIN(8.5, d * 0.34));
    if (dualCam) {
        CGFloat groupW = sensSize + 5.0 + lensSize;
        CGFloat startX = (camW - groupW) * 0.5;
        self.cameraSecondLensView.hidden = NO;
        self.cameraSecondLensView.frame = CGRectMake(startX, (d - sensSize) * 0.5, sensSize, sensSize);
        self.cameraSecondLensView.layer.cornerRadius = sensSize * 0.5;
        self.cameraLensView.frame = CGRectMake(startX + sensSize + 5.0, (d - lensSize) * 0.5, lensSize, lensSize);
    } else {
        self.cameraSecondLensView.hidden = YES;
        self.cameraLensView.frame = CGRectMake((camW - lensSize) * 0.5, (d - lensSize) * 0.5, lensSize, lensSize);
    }
    self.cameraLensView.layer.cornerRadius = lensSize * 0.5;

    CGFloat g = MAX(2.2, lensSize * 0.24);
    self.cameraGlintView.frame = CGRectMake(lensSize * 0.22, lensSize * 0.20, g, g);
    self.cameraGlintView.layer.cornerRadius = g * 0.5;

    BOOL shouldShow = (mode == KZIslandModeIdle && showIdle);
    self.cameraBubbleView.alpha = shouldShow ? 1.0 : 0.0;
    self.cameraBubbleView.hidden = !shouldShow;
}

#pragma mark - Target Mode & Layout

- (BOOL)isExpandedCardMode:(KZIslandMode)mode {
    return mode == KZIslandModeExpandedMusic
        || mode == KZIslandModeFlashlightCard
        || mode == KZIslandModeTimerExpanded
        || mode == KZIslandModeQuickActions;
}

- (KZIslandMode)resolvedTargetMode {
    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];

    if (p.callIndicatorEnabled && self.hasIncomingCall) return KZIslandModeIncomingCall;
    if (self.showingTransient) return self.transientMode;
    if ([self isExpandedCardMode:self.overlayCardMode]) {
        if (self.overlayCardMode == KZIslandModeExpandedMusic && !p.nowPlayingEnabled) {
            return KZIslandModeIdle;
        }
        return self.overlayCardMode;
    }
    if (p.callIndicatorEnabled && self.hasActiveCall) return KZIslandModeActiveCall;
    if (self.timerRunning) return KZIslandModeTimerCompact;
    if (p.nowPlayingEnabled && self.hasMedia && self.isPlaying) return KZIslandModeCompactMusic;
    return KZIslandModeIdle;
}

- (void)updateSplitBubbleForPrimaryMode:(KZIslandMode)mode targetFrame:(CGRect)pillFrame {
    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];
    if (!p.splitBubbleEnabled || self.showingTransient || mode == KZIslandModeIncomingCall || [self isExpandedCardMode:mode]) {
        self.splitBubbleButton.hidden = YES;
        self.splitBubbleKind = 0;
        return;
    }

    NSInteger kind = 0;
    NSString *sym = nil;
    UIColor *tint = nil;

    if (mode == KZIslandModeCompactMusic) {
        if (self.screenRecording) { kind = 3; sym = @"record.circle.fill"; tint = [UIColor systemRedColor]; }
        else if (self.timerRunning) { kind = 2; sym = @"timer"; tint = [UIColor systemOrangeColor]; }
        else if (self.flashlightLevel > 0) { kind = 1; sym = @"flashlight.on.fill"; tint = [UIColor colorWithRed:1.0 green:0.86 blue:0.35 alpha:1.0]; }
    } else if (mode == KZIslandModeTimerCompact && self.flashlightLevel > 0) {
        kind = 1; sym = @"flashlight.on.fill"; tint = [UIColor colorWithRed:1.0 green:0.86 blue:0.35 alpha:1.0];
    }

    if (kind == 0) {
        self.splitBubbleButton.hidden = YES;
        self.splitBubbleKind = 0;
        return;
    }

    self.splitBubbleKind = kind;
    CGFloat d = CGRectGetHeight(pillFrame);
    self.splitBubbleButton.frame = CGRectMake(CGRectGetMaxX(pillFrame) + 6.0, CGRectGetMinY(pillFrame), d, d);
    self.splitBubbleButton.layer.cornerRadius = d * 0.5;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:MAX(10.0, d * 0.44) weight:UIImageSymbolWeightSemibold];
    [self.splitBubbleButton setImage:[UIImage systemImageNamed:sym withConfiguration:cfg] forState:UIControlStateNormal];
    self.splitBubbleButton.tintColor = tint;
    self.splitBubbleButton.hidden = NO;
}

- (void)updatePresentationAnimated:(BOOL)animated {
    if (!self.window || !self.pillView) return;

    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];
    BOOL shouldHideWindow = !p.enabled
                            || (self.isLocked && !p.showOnLockScreen)
                            || (self.isLandscape && p.hideInLandscape);

    if (shouldHideWindow) {
        self.overlayCardMode = KZIslandModeIdle;
        self.dismissBackdrop.hidden = YES;
        self.splitBubbleButton.hidden = YES;
        self.cameraBubbleView.hidden = YES;
        self.window.interactiveView = self.pillView;
        self.window.hidden = YES;
        return;
    }

    BOOL hideForBanner = (p.hideDuringNotifications && self.bannerActive && !self.hasIncomingCall);
    if (hideForBanner) {
        self.dismissBackdrop.hidden = YES;
        self.window.interactiveView = nil;
        self.window.secondaryInteractiveView = nil;
        self.window.passThroughEnabled = NO;
        if (animated && !self.window.hidden) {
            [UIView animateWithDuration:0.18
                                  delay:0.0
                                options:UIViewAnimationOptionCurveEaseIn | UIViewAnimationOptionBeginFromCurrentState
                             animations:^{
                self.pillView.alpha = 0.0;
                self.cameraBubbleView.alpha = 0.0;
                self.splitBubbleButton.alpha = 0.0;
            } completion:^(BOOL finished) {
                if (self.bannerActive && [KZIslandPrefs sharedPrefs].hideDuringNotifications && !self.hasIncomingCall) {
                    self.window.hidden = YES;
                }
            }];
        } else {
            self.pillView.alpha = 0.0;
            self.cameraBubbleView.alpha = 0.0;
            self.splitBubbleButton.alpha = 0.0;
            self.window.hidden = YES;
        }
        return;
    }

    self.window.passThroughEnabled = YES;
    BOOL wasWindowHidden = self.window.hidden;
    CGRect bounds = self.rootVC.view.bounds;
    if (CGRectGetWidth(bounds) < 10.0) bounds = [UIScreen mainScreen].bounds;

    KZIslandMode mode = [self resolvedTargetMode];
    CGSize size = [self.pillView desiredSizeForMode:mode containerWidth:CGRectGetWidth(bounds)];

    KZIslandNotchShape shape = p.notchShape;
    BOOL hideIdle = (mode == KZIslandModeIdle && (p.idleStyle == KZIslandIdleStyleAutoHide || self.isTempDismissed));
    BOOL shapeSupportsDetachedCam = (shape == KZIslandShapeDualHole) || (shape == KZIslandShapePill && !p.mergeCameraWithClock);
    BOOL showDetachedCam = (mode == KZIslandModeIdle && !hideIdle && shapeSupportsDetachedCam);
    CGFloat targetAlpha = hideIdle ? 0.0 : 1.0;
    self.splitBubbleButton.alpha = 1.0;

    // When detached, center the [Clock Pill] + (6pt) + [Camera Dot] pair cleanly together!
    CGFloat pairGap = showDetachedCam ? 6.0 : 0.0;
    CGFloat camW = showDetachedCam ? [self cameraBubbleWidthForHeight:size.height] : 0.0;
    CGFloat groupW = size.width + pairGap + camW;

    CGFloat x = (CGRectGetWidth(bounds) - groupW) * 0.5 + p.offsetX;
    x = MAX(6.0, MIN(CGRectGetWidth(bounds) - groupW - 6.0, x));
    BOOL topFlushShape = (shape == KZIslandShapeNotch || shape == KZIslandShapeWideBar || shape == KZIslandShapeWaterdrop);
    BOOL expandedCard = [self isExpandedCardMode:mode] || mode == KZIslandModeIncomingCall;
    CGFloat targetY = (topFlushShape && !expandedCard) ? 0.0 : p.offsetY;
    CGRect targetFrame = CGRectMake(x, targetY, size.width, size.height);

    BOOL expanded = [self isExpandedCardMode:mode];
    if (expanded) {
        self.dismissBackdrop.hidden = NO;
        self.window.interactiveView = self.rootVC.view;
        self.window.secondaryInteractiveView = nil;
    } else {
        self.dismissBackdrop.hidden = YES;
        self.window.interactiveView = self.pillView;
        self.window.secondaryInteractiveView = (self.splitBubbleKind != 0) ? self.splitBubbleButton : nil;
    }

    if (mode == KZIslandModeQuickActions) {
        [self.pillView updateQuickActionStatesFlashlight:(self.flashlightLevel > 0)
                                                   muted:self.lastMuted
                                            timerRunning:self.timerRunning];
    }

    KZIslandMode prevMode = self.pillView.currentMode;
    [self.pillView transitionToMode:mode animated:(animated && !wasWindowHidden)];

    // If frame & alpha match (or already sitting in ExpandedMusic), skip spring bounce!
    BOOL frameMatches = CGRectEqualToRect(CGRectIntegral(self.pillView.frame), CGRectIntegral(targetFrame));
    BOOL alphaMatches = fabsf((float)(self.pillView.alpha - targetAlpha)) < 0.01f;
    BOOL camMatches = (self.cameraBubbleView.hidden == !showDetachedCam);
    if (frameMatches && alphaMatches && camMatches) {
        [self updateSplitBubbleForPrimaryMode:mode targetFrame:targetFrame];
        [self layoutCameraBubbleForMode:mode pillFrame:targetFrame showIdle:showDetachedCam];
        if (wasWindowHidden) {
            [self.pillView layoutIfNeeded];
            self.window.hidden = NO;
        }
        return;
    }
    if (mode == KZIslandModeExpandedMusic && prevMode == KZIslandModeExpandedMusic && !hideIdle) {
        self.pillView.frame = targetFrame;
        self.pillView.alpha = targetAlpha;
        [self updateSplitBubbleForPrimaryMode:mode targetFrame:targetFrame];
        [self layoutCameraBubbleForMode:mode pillFrame:targetFrame showIdle:NO];
        if (wasWindowHidden) {
            [self.pillView layoutIfNeeded];
            self.window.hidden = NO;
        }
        return;
    }

    if (animated && !wasWindowHidden) {
        if (showDetachedCam) {
            self.cameraBubbleView.hidden = NO;
        }
        [UIView animateWithDuration:0.46
                              delay:0.0
             usingSpringWithDamping:0.82
              initialSpringVelocity:0.55
                            options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                         animations:^{
            self.pillView.frame = targetFrame;
            self.pillView.alpha = targetAlpha;
            [self updateSplitBubbleForPrimaryMode:mode targetFrame:targetFrame];
            [self layoutCameraBubbleForMode:mode pillFrame:targetFrame showIdle:showDetachedCam];
            [self.pillView layoutIfNeeded];
        } completion:nil];
    } else {
        self.pillView.frame = targetFrame;
        self.pillView.alpha = targetAlpha;
        [self updateSplitBubbleForPrimaryMode:mode targetFrame:targetFrame];
        [self layoutCameraBubbleForMode:mode pillFrame:targetFrame showIdle:showDetachedCam];
        [self.pillView layoutIfNeeded];
        if (wasWindowHidden) {
            self.window.hidden = NO;
        }
    }
}

#pragma mark - Transient Notices

- (void)showTransientMode:(KZIslandMode)mode duration:(NSTimeInterval)duration {
    if (!self.started || !self.pillView || !self.window) return;
    if (![KZIslandPrefs sharedPrefs].enabled) return;
    if (self.isLocked && ![KZIslandPrefs sharedPrefs].showOnLockScreen) return;
    if (self.isLandscape && [KZIslandPrefs sharedPrefs].hideInLandscape) return;
    if (mode != KZIslandModeIncomingCall && (CACurrentMediaTime() - self.launchTime) < 4.0) {
        return;
    }

    self.isTempDismissed = NO;
    self.showingTransient = YES;
    self.transientMode = mode;

    [self.noticeDismissTimer invalidate];
    NSTimeInterval d = (duration > 0.5) ? duration : [KZIslandPrefs sharedPrefs].noticeDuration;
    self.noticeDismissTimer = [NSTimer scheduledTimerWithTimeInterval:d
                                                               target:self
                                                             selector:@selector(dismissTransient)
                                                             userInfo:nil
                                                              repeats:NO];
    [self updatePresentationAnimated:YES];
}

- (void)dismissTransient {
    [self.noticeDismissTimer invalidate];
    self.noticeDismissTimer = nil;
    self.showingTransient = NO;
    [self updatePresentationAnimated:YES];
}

- (void)showNoticeSymbol:(NSString *)symbol color:(UIColor *)color title:(NSString *)title subtitle:(NSString *)subtitle {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.pillView configureNoticeWithSymbol:symbol color:color title:title subtitle:subtitle];
        [self showTransientMode:KZIslandModeNotice duration:[KZIslandPrefs sharedPrefs].noticeDuration];
    });
}

#pragma mark - MediaRemote Integration (Anti-Flicker)

- (void)handleMediaInfoDidChange {
    NSTimeInterval elapsed = CACurrentMediaTime() - self.lastMediaTapTime;
    if (elapsed < 0.55) {
        if (!self.deferredMediaRefreshPending) {
            self.deferredMediaRefreshPending = YES;
            double wait = MAX(0.08, 0.60 - elapsed);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                self.deferredMediaRefreshPending = NO;
                [self refreshMediaInfoWithArtwork:!self.hasRealArtwork];
            });
        }
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [self refreshMediaInfoWithArtwork:!self.hasRealArtwork];
    });
}

- (void)handleArtworkDidChange {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.hasRealArtwork = NO;
        self.artworkFetchInFlight = NO;
        self.artworkRetryCount = 0;
        self.lastFetchedArtworkIdentifier = nil;
        self.lastCapturedCGImageAddr = 0;
        self.lastCapturedArtworkSize = CGSizeZero;
        [self pullArtworkFromNowPlayingController];
        [self refreshMediaInfoWithArtwork:YES];
    });
}

- (void)handleDirectNowPlayingInfo:(NSDictionary *)info {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (info && info.count > 0) {
            [self processNowPlayingDictionary:info fromMRCallback:NO];
        }
        if (!self.hasRealArtwork || CACurrentMediaTime() - self.lastMediaTapTime >= 0.55) {
            [self refreshMediaInfoWithArtwork:!self.hasRealArtwork];
        }
    });
}

- (void)handleCapturedArtwork:(UIImage *)image {
    if (!image || ![image isKindOfClass:[UIImage class]]) return;
    if (image.size.width < 20.0 || image.size.height < 20.0) return;

    uintptr_t addr = (uintptr_t)image.CGImage;
    CGSize sz = image.size;
    if (addr != 0 && addr == self.lastCapturedCGImageAddr && CGSizeEqualToSize(sz, self.lastCapturedArtworkSize)) {
        return;
    }
    self.lastCapturedCGImageAddr = addr;
    self.lastCapturedArtworkSize = sz;

    dispatch_async(dispatch_get_main_queue(), ^{
        self.mediaArtwork = image;
        self.hasRealArtwork = YES;
        [self.pillView updateMediaTitle:self.mediaTitle
                                 artist:self.mediaArtist
                                artwork:self.mediaArtwork
                              isPlaying:self.isPlaying
                                elapsed:[self currentEstimatedElapsed]
                               duration:self.mediaDuration
                              routeName:self.currentAudioRouteName];
    });
}

- (UIImage *)currentNowPlayingAppIconFallback {
    Class cls = NSClassFromString(@"SBMediaController");
    if (!cls) return nil;
    SBMediaController *mc = (SBMediaController *)[cls sharedInstance];
    if (!mc || ![mc respondsToSelector:@selector(nowPlayingApplication)]) return nil;
    SBApplication *app = [mc nowPlayingApplication];
    NSString *bundleID = app.bundleIdentifier;
    if (bundleID.length > 0 && [UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) {
        return [UIImage _applicationIconImageForBundleIdentifier:bundleID format:0 scale:[UIScreen mainScreen].scale];
    }
    return nil;
}

- (void)processNowPlayingDictionary:(NSDictionary *)info fromMRCallback:(BOOL)fromMR {
    KZLoadMediaRemote();
    if (!info || ![info isKindOfClass:[NSDictionary class]] || info.count == 0) {
        if (fromMR && self.overlayCardMode != KZIslandModeExpandedMusic && (CACurrentMediaTime() - self.lastMediaTapTime) > 1.2) {
            self.hasMedia = NO;
            self.isPlaying = NO;
            self.mediaTitle = nil;
            self.mediaArtist = nil;
            self.mediaArtwork = nil;
            self.hasRealArtwork = NO;
            self.lastArtworkTrackKey = nil;
            self.lastCapturedCGImageAddr = 0;
            self.lastCapturedArtworkSize = CGSizeZero;
            [self updatePresentationAnimated:YES];
        }
        return;
    }

    NSString *newTitle = KZMRInfoValue(info, sym_MRTitleKey, @"kMRMediaRemoteNowPlayingInfoTitle");
    NSString *newArtist = KZMRInfoValue(info, sym_MRArtistKey, @"kMRMediaRemoteNowPlayingInfoArtist");
    NSNumber *durationNum = KZMRInfoValue(info, sym_MRDurationKey, @"kMRMediaRemoteNowPlayingInfoDuration");
    NSNumber *elapsedNum = KZMRInfoValue(info, sym_MRElapsedKey, @"kMRMediaRemoteNowPlayingInfoElapsedTime");
    NSDate *timestamp = KZMRInfoValue(info, sym_MRTimestampKey, @"kMRMediaRemoteNowPlayingInfoTimestamp");
    NSNumber *rateNum = KZMRInfoValue(info, sym_MRRateKey, @"kMRMediaRemoteNowPlayingInfoPlaybackRate");

    if (newTitle && ![newTitle isKindOfClass:[NSString class]]) newTitle = nil;
    if (newArtist && ![newArtist isKindOfClass:[NSString class]]) newArtist = nil;

    // Partial update (common on Pause/Seek): keep existing title, artist, and artwork untouched!
    BOOL hasTrackMetadata = (newTitle.length > 0 || newArtist.length > 0);
    BOOL trackChanged = NO;
    NSString *trackKey = self.lastArtworkTrackKey ?: @"";
    if (hasTrackMetadata) {
        NSString *candidateKey = [NSString stringWithFormat:@"%@|%@",
                                  newTitle.length > 0 ? newTitle : (self.mediaTitle ?: @""),
                                  newArtist.length > 0 ? newArtist : (self.mediaArtist ?: @"")];
        trackChanged = ![candidateKey isEqualToString:trackKey];
        trackKey = candidateKey;
        if (trackChanged) {
            self.lastArtworkTrackKey = trackKey;
            self.hasRealArtwork = NO;
            self.artworkFetchInFlight = NO;
            self.artworkRetryCount = 0;
            self.lastFetchedArtworkIdentifier = nil;
            self.lastCapturedCGImageAddr = 0;
            self.lastCapturedArtworkSize = CGSizeZero;
            [self pullArtworkFromNowPlayingController];
        }
        if (newTitle.length > 0) self.mediaTitle = newTitle;
        if (newArtist.length > 0) self.mediaArtist = newArtist;
    }

    if (durationNum && [durationNum isKindOfClass:[NSNumber class]]) self.mediaDuration = durationNum.doubleValue;
    if (elapsedNum && [elapsedNum isKindOfClass:[NSNumber class]]) self.mediaBaseElapsed = elapsedNum.doubleValue;
    if (timestamp && [timestamp isKindOfClass:[NSDate class]]) self.mediaTimestamp = timestamp;
    else if (!self.mediaTimestamp) self.mediaTimestamp = [NSDate date];

    UIImage *extracted = KZExtractArtworkFromInfo(info);
    if (!extracted && (trackChanged || !self.hasRealArtwork)) {
        // Also check SBMediaController _nowPlayingInfo for third-party apps
        @try {
            Class cls = NSClassFromString(@"SBMediaController");
            SBMediaController *mc = cls ? (SBMediaController *)[cls sharedInstance] : nil;
            if (mc && [mc respondsToSelector:@selector(_nowPlayingInfo)]) {
                NSDictionary *sbInfo = [mc _nowPlayingInfo];
                if ([sbInfo isKindOfClass:[NSDictionary class]]) {
                    extracted = KZExtractArtworkFromInfo(sbInfo);
                }
            }
        } @catch (__unused NSException *e) {}
    }

    if (extracted) {
        self.mediaArtwork = extracted;
        self.hasRealArtwork = YES;
    } else if (!self.hasRealArtwork) {
        // Keep app icon only as temporary placeholder while requesting real 600x600 artwork
        UIImage *appIcon = [self currentNowPlayingAppIconFallback];
        if (appIcon && (trackChanged || !self.mediaArtwork)) self.mediaArtwork = appIcon;

        // Directly invoke Apple's MRMediaRemoteGetNowPlayingArtwork (same 600x600 legacy queue request CC uses!)
        if (self.mediaTitle.length > 0 || self.mediaArtist.length > 0) {
            [self fetchArtworkViaMediaRemoteForTrackKey:trackKey];
        }

        if (self.artworkRetryCount < 6 && (self.mediaTitle.length > 0 || self.mediaArtist.length > 0)) {
            self.artworkRetryCount++;
            double delays[] = {0.08, 0.25, 0.60, 1.20, 2.50, 4.00};
            double delay = delays[MIN(5, MAX(0, (int)self.artworkRetryCount - 1))];
            NSString *expectedKey = [trackKey copy];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (!self.hasRealArtwork && [expectedKey isEqualToString:(self.lastArtworkTrackKey ?: @"")]) {
                    [self fetchArtworkViaMediaRemoteForTrackKey:expectedKey];
                    [self refreshMediaInfoWithArtwork:YES];
                }
            });
        }
    }

    self.hasMedia = (self.mediaTitle.length > 0 || self.mediaArtist.length > 0 || self.hasRealArtwork);
    if (rateNum && [rateNum isKindOfClass:[NSNumber class]] && (CACurrentMediaTime() - self.lastMediaTapTime >= 0.55)) {
        self.isPlaying = (rateNum.doubleValue > 0.01);
    }

    if (fromMR && fn_MRGetPlaying) {
        fn_MRGetPlaying(dispatch_get_main_queue(), ^(Boolean playing) {
            if (CACurrentMediaTime() - self.lastMediaTapTime >= 0.55) {
                self.isPlaying = (BOOL)playing;
            }
            [self applyMediaToPill];
        });
    } else {
        [self applyMediaToPill];
    }
}

#pragma mark - Live MRNowPlayingController (Direct 3rd-Party Artwork — No Control Center Needed!)

static id KZSafeKVC(id obj, NSString *key) {
    if (!obj || !key.length) return nil;
    @try {
        return [obj valueForKey:key];
    } @catch (__unused NSException *e) {
        return nil;
    }
}

static void KZSafeSetKVC(id obj, NSString *key, id value) {
    if (!obj || !key.length) return;
    @try {
        [obj setValue:value forKey:key];
    } @catch (__unused NSException *e) {}
}

- (void)startNowPlayingControllerIfNeeded {
    if (self.mrNowPlayingController) return;
    @try {
        NSBundle *mrBundle = [NSBundle bundleWithPath:@"/System/Library/PrivateFrameworks/MediaRemote.framework"];
        [mrBundle loadAndReturnError:nil];

        Class ctrlCls = NSClassFromString(@"MRNowPlayingController");
        Class configCls = NSClassFromString(@"MRNowPlayingControllerConfiguration");
        Class destCls = NSClassFromString(@"MRDestination");
        Class reqCls = NSClassFromString(@"MRPlaybackQueueRequest");
        if (!ctrlCls) return;

        id config = nil;
        SEL localRouteSel = sel_registerName("localRouteController");
        if ([ctrlCls respondsToSelector:localRouteSel]) {
            id localCtrl = ((id (*)(id, SEL))objc_msgSend)(ctrlCls, localRouteSel);
            id baseCfg = KZSafeKVC(localCtrl, @"configuration");
            if (baseCfg && [baseCfg respondsToSelector:@selector(copy)]) {
                config = [baseCfg copy];
            } else {
                config = baseCfg;
            }
        }

        if (!config && configCls && destCls) {
            id dest = nil;
            SEL localDestSel = sel_registerName("localDestination");
            SEL userDestSel = sel_registerName("userSelectedDestination");
            if ([destCls respondsToSelector:localDestSel]) {
                dest = ((id (*)(id, SEL))objc_msgSend)(destCls, localDestSel);
            } else if ([destCls respondsToSelector:userDestSel]) {
                dest = ((id (*)(id, SEL))objc_msgSend)(destCls, userDestSel);
            }
            if (dest) {
                id allocCfg = [configCls alloc];
                SEL initDestSel = sel_registerName("initWithDestination:");
                if ([allocCfg respondsToSelector:initDestSel]) {
                    config = ((id (*)(id, SEL, id))objc_msgSend)(allocCfg, initDestSel, dest);
                }
            }
        }

        if (!config) return;

        // Configure persistent playback queue subscription with real 600x600 artwork requests!
        KZSafeSetKVC(config, @"singleShot", @NO);
        KZSafeSetKVC(config, @"requestPlaybackState", @YES);
        KZSafeSetKVC(config, @"requestPlaybackQueue", @YES);
        KZSafeSetKVC(config, @"requestClientProperties", @YES);

        if (reqCls) {
            id request = nil;
            SEL defReqSel = sel_registerName("defaultPlaybackQueueRequest");
            if ([reqCls respondsToSelector:defReqSel]) {
                request = ((id (*)(id, SEL))objc_msgSend)(reqCls, defReqSel);
            }
            if (!request) {
                request = [[reqCls alloc] init];
            }
            if (request) {
                KZSafeSetKVC(request, @"location", @0);
                KZSafeSetKVC(request, @"length", @1);
                KZSafeSetKVC(request, @"includeMetadata", @YES);
                KZSafeSetKVC(request, @"includeInfo", @YES);
                KZSafeSetKVC(request, @"includeLanguageOptions", @NO);
                KZSafeSetKVC(request, @"includeLyrics", @NO);
                KZSafeSetKVC(request, @"artworkWidth", @600);
                KZSafeSetKVC(request, @"artworkHeight", @600);
                KZSafeSetKVC(request, @"cachingPolicy", @2);
                KZSafeSetKVC(config, @"playbackQueueRequest", request);
            }
        }

        SEL initCfgSel = sel_registerName("initWithConfiguration:");
        id allocCtrl = [ctrlCls alloc];
        id controller = nil;
        if ([allocCtrl respondsToSelector:initCfgSel]) {
            controller = ((id (*)(id, SEL, id))objc_msgSend)(allocCtrl, initCfgSel, config);
        }
        if (!controller) return;

        SEL setDelegateSel = sel_registerName("setDelegate:");
        if ([controller respondsToSelector:setDelegateSel]) {
            ((void (*)(id, SEL, id))objc_msgSend)(controller, setDelegateSel, self);
        }

        self.mrNowPlayingController = controller;

        SEL beginSel = sel_registerName("beginLoadingUpdates");
        if ([controller respondsToSelector:beginSel]) {
            ((void (*)(id, SEL))objc_msgSend)(controller, beginSel);
        }

        [self pullArtworkFromNowPlayingController];
    } @catch (__unused NSException *e) {}
}

- (void)pullArtworkFromNowPlayingController {
    if (!self.mrNowPlayingController) {
        [self startNowPlayingControllerIfNeeded];
    }
    id controller = self.mrNowPlayingController;
    if (!controller) return;

    @try {
        id cachedResponse = KZSafeKVC(controller, @"response");
        if (cachedResponse) {
            [self processNowPlayingResponse:cachedResponse];
        }

        // Throttle active performRequestWithCompletion: calls to avoid spamming mediaremoted
        NSTimeInterval now = CACurrentMediaTime();
        if (!self.hasRealArtwork && (now - self.lastNPControllerPollTime) > 0.35) {
            self.lastNPControllerPollTime = now;
            SEL performSel = sel_registerName("performRequestWithCompletion:");
            if ([controller respondsToSelector:performSel]) {
                __weak typeof(self) weakSelf = self;
                void (^done)(id, NSError *) = ^(id response, NSError *error) {
                    __strong typeof(weakSelf) self = weakSelf;
                    if (!self || !response) return;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [self processNowPlayingResponse:response];
                    });
                };
                ((void (*)(id, SEL, id))objc_msgSend)(controller, performSel, done);
            }
        }
    } @catch (__unused NSException *e) {}
}

- (void)processNowPlayingResponse:(id)response {
    if (!response) return;
    @try {
        id queue = KZSafeKVC(response, @"playbackQueue");
        NSArray *items = KZSafeKVC(queue, @"contentItems");
        if ([items isKindOfClass:[NSArray class]] && items.count > 0) {
            NSInteger location = [KZSafeKVC(queue, @"location") integerValue];
            id current = (location >= 0 && location < (NSInteger)items.count)
                ? items[(NSUInteger)location]
                : items.firstObject;
            [self extractArtworkAndMetadataFromContentItem:current];
        }
    } @catch (__unused NSException *e) {}
}

- (UIImage *)extractImageFromArtworkObject:(id)artwork {
    if (!artwork) return nil;
    @try {
        NSData *data = nil;
        id rawData = KZSafeKVC(artwork, @"imageData");
        if ([rawData isKindOfClass:[NSData class]]) {
            data = (NSData *)rawData;
        }
        if ((!data || data.length < 64) && [artwork respondsToSelector:sel_registerName("copyImageData")]) {
            id copied = ((id (*)(id, SEL))objc_msgSend)(artwork, sel_registerName("copyImageData"));
            if ([copied isKindOfClass:[NSData class]]) {
                data = (NSData *)copied;
            }
        }
        if (data && data.length > 64) {
            UIImage *img = [UIImage imageWithData:data];
            if (img && img.size.width >= 20.0 && img.size.height >= 20.0) return img;
        }
        id directImg = KZSafeKVC(artwork, @"artworkImage");
        if ([directImg isKindOfClass:[UIImage class]]) {
            UIImage *img = (UIImage *)directImg;
            if (img.size.width >= 20.0 && img.size.height >= 20.0) return img;
        }
    } @catch (__unused NSException *e) {}
    return nil;
}

- (void)extractArtworkAndMetadataFromContentItem:(id)item {
    if (!item) return;
    @try {
        id metadata = KZSafeKVC(item, @"metadata");
        NSString *itemTitle = KZSafeKVC(metadata, @"title");
        NSString *itemArtist = KZSafeKVC(metadata, @"trackArtistName") ?: KZSafeKVC(metadata, @"albumArtistName");
        NSString *artId = KZSafeKVC(metadata, @"artworkIdentifier");

        if (![itemTitle isKindOfClass:[NSString class]]) itemTitle = nil;
        if (![itemArtist isKindOfClass:[NSString class]]) itemArtist = nil;
        if (![artId isKindOfClass:[NSString class]]) artId = nil;

        UIImage *img = [self extractImageFromArtworkObject:KZSafeKVC(item, @"artwork")];
        if (!img && metadata) {
            id metaArt = KZSafeKVC(metadata, @"artworkData");
            if ([metaArt isKindOfClass:[NSData class]] && ((NSData *)metaArt).length > 64) {
                UIImage *decoded = [UIImage imageWithData:(NSData *)metaArt];
                if (decoded && decoded.size.width >= 20.0 && decoded.size.height >= 20.0) img = decoded;
            }
        }
        if (!img && metadata) {
            NSDictionary *extra = KZSafeKVC(metadata, @"nowPlayingInfo");
            if ([extra isKindOfClass:[NSDictionary class]]) {
                img = KZExtractArtworkFromInfo(extra);
            }
        }

        // Sync title/artist if we caught a richer item from MRNowPlayingController
        BOOL trackChanged = NO;
        if (itemTitle.length > 0) {
            NSString *candidateKey = [NSString stringWithFormat:@"%@|%@",
                                      itemTitle,
                                      itemArtist.length > 0 ? itemArtist : (self.mediaArtist ?: @"")];
            if (!self.lastArtworkTrackKey || ![self.mediaTitle isEqualToString:itemTitle]) {
                trackChanged = (self.mediaTitle.length > 0 && ![self.mediaTitle isEqualToString:itemTitle]);
                self.mediaTitle = itemTitle;
                if (itemArtist.length > 0) self.mediaArtist = itemArtist;
                self.lastArtworkTrackKey = candidateKey;
                self.hasMedia = YES;
            } else if (itemArtist.length > 0 && self.mediaArtist.length == 0) {
                self.mediaArtist = itemArtist;
                self.lastArtworkTrackKey = candidateKey;
            }
        }

        if (!img) return;

        // Avoid redundant UI churn if the exact same artworkIdentifier & image are already shown
        if (!trackChanged && self.hasRealArtwork && artId.length > 0 && [artId isEqualToString:self.lastFetchedArtworkIdentifier]) {
            return;
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            self.mediaArtwork = img;
            self.hasRealArtwork = YES;
            if (artId.length > 0) self.lastFetchedArtworkIdentifier = artId;
            self.lastCapturedCGImageAddr = (uintptr_t)img.CGImage;
            self.lastCapturedArtworkSize = img.size;
            self.hasMedia = (self.mediaTitle.length > 0 || self.mediaArtist.length > 0 || self.hasRealArtwork);
            [self.pillView updateMediaTitle:self.mediaTitle
                                     artist:self.mediaArtist
                                    artwork:self.mediaArtwork
                                  isPlaying:self.isPlaying
                                    elapsed:[self currentEstimatedElapsed]
                                   duration:self.mediaDuration
                                  routeName:self.currentAudioRouteName];
        });
    } @catch (__unused NSException *e) {}
}

- (void)controller:(id)controller didLoadResponse:(id)response {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self processNowPlayingResponse:response];
    });
}

- (void)controller:(id)controller didUpdateResponse:(id)response {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self processNowPlayingResponse:response];
    });
}

- (void)controller:(id)controller playbackQueueDidChangeFrom:(id)fromQueue to:(id)toQueue {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSArray *items = KZSafeKVC(toQueue, @"contentItems");
        if ([items isKindOfClass:[NSArray class]] && items.count > 0) {
            NSInteger location = [KZSafeKVC(toQueue, @"location") integerValue];
            id current = (location >= 0 && location < (NSInteger)items.count)
                ? items[(NSUInteger)location]
                : items.firstObject;
            [self extractArtworkAndMetadataFromContentItem:current];
        }
    });
}

- (void)controller:(id)controller didLoadArtworkForContentItems:(NSArray *)contentItems {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![contentItems isKindOfClass:[NSArray class]]) return;
        for (id item in contentItems) {
            [self extractArtworkAndMetadataFromContentItem:item];
            if (self.hasRealArtwork) break;
        }
    });
}

- (void)controller:(id)controller contentItemsDidUpdate:(NSArray *)contentItems {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![contentItems isKindOfClass:[NSArray class]]) return;
        for (id item in contentItems) {
            [self extractArtworkAndMetadataFromContentItem:item];
        }
    });
}

- (void)fetchArtworkViaMediaRemoteForTrackKey:(NSString *)expectedKey {
    // Primary pipeline: live MRNowPlayingController (requests artwork directly from app!)
    [self pullArtworkFromNowPlayingController];

    // Secondary backup pipeline: MRMediaRemoteGetNowPlayingArtwork
    KZLoadMediaRemote();
    if (!fn_MRGetArtwork || self.artworkFetchInFlight || self.hasRealArtwork) return;

    self.artworkFetchInFlight = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self.artworkFetchInFlight) self.artworkFetchInFlight = NO;
    });
    CFTypeRef origin = fn_MRGetLocalOrigin ? fn_MRGetLocalOrigin() : NULL;
    dispatch_queue_t q = self.artworkQueue ?: dispatch_get_main_queue();
    NSString *keyCopy = [expectedKey copy];
    NSString *expectedTitle = [self.mediaTitle copy];
    __weak typeof(self) weakSelf = self;

    @try {
        fn_MRGetArtwork(origin, q, ^(id artwork) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;

            UIImage *img = [self extractImageFromArtworkObject:artwork];
            if (!img && [artwork isKindOfClass:[NSData class]] && ((NSData *)artwork).length > 64) {
                UIImage *decoded = [UIImage imageWithData:(NSData *)artwork];
                if (decoded && decoded.size.width >= 20.0 && decoded.size.height >= 20.0) {
                    img = decoded;
                }
            }

            dispatch_async(dispatch_get_main_queue(), ^{
                self.artworkFetchInFlight = NO;
                if (!img) return;
                // Only reject if the song title genuinely changed (avoids dropping valid artwork when artist fills in 50ms later!)
                BOOL titleMatches = (expectedTitle.length == 0 || [expectedTitle isEqualToString:(self.mediaTitle ?: @"")]);
                BOOL keyMatches = (keyCopy.length == 0 || [keyCopy isEqualToString:(self.lastArtworkTrackKey ?: @"")]);
                if (!titleMatches && !keyMatches) return;

                self.mediaArtwork = img;
                self.hasRealArtwork = YES;
                self.lastCapturedCGImageAddr = (uintptr_t)img.CGImage;
                self.lastCapturedArtworkSize = img.size;
                [self.pillView updateMediaTitle:self.mediaTitle
                                         artist:self.mediaArtist
                                        artwork:self.mediaArtwork
                                      isPlaying:self.isPlaying
                                        elapsed:[self currentEstimatedElapsed]
                                       duration:self.mediaDuration
                                      routeName:self.currentAudioRouteName];
            });
        });
    } @catch (__unused NSException *e) {
        self.artworkFetchInFlight = NO;
    }
}

- (void)refreshAudioRouteName {
    AVAudioSessionPortDescription *outPort = [AVAudioSession sharedInstance].currentRoute.outputs.firstObject;
    if (!outPort) {
        self.currentAudioRouteName = @"";
        return;
    }
    if ([outPort.portType isEqualToString:AVAudioSessionPortBuiltInSpeaker]) {
        self.currentAudioRouteName = @"";
    } else {
        self.currentAudioRouteName = outPort.portName ?: @"";
    }
}

- (void)refreshMediaInfo {
    [self refreshMediaInfoWithArtwork:!self.hasRealArtwork];
}

- (void)refreshMediaInfoWithArtwork:(BOOL)includeArtwork {
    KZLoadMediaRemote();
    if (includeArtwork && !self.hasRealArtwork && (self.mediaTitle.length > 0 || self.mediaArtist.length > 0)) {
        [self fetchArtworkViaMediaRemoteForTrackKey:(self.lastArtworkTrackKey ?: @"")];
    }

    __weak typeof(self) weakSelf = self;
    void (^completion)(CFDictionaryRef) = ^(CFDictionaryRef infoRef) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [self processNowPlayingDictionary:(__bridge NSDictionary *)infoRef fromMRCallback:YES];
    };

    if (fn_MRGetInfoOpt) {
        CFTypeRef origin = fn_MRGetLocalOrigin ? fn_MRGetLocalOrigin() : NULL;
        fn_MRGetInfoOpt(origin, includeArtwork ? true : false, dispatch_get_main_queue(), completion);
        return;
    }
    if (fn_MRGetInfo) {
        fn_MRGetInfo(dispatch_get_main_queue(), completion);
        return;
    }
    [self refreshMediaFallbackFromSB];
}

- (void)refreshMediaFallbackFromSB {
    Class cls = NSClassFromString(@"SBMediaController");
    if (!cls) return;
    SBMediaController *mc = (SBMediaController *)[cls sharedInstance];
    if (!mc) return;
    self.hasMedia = [mc respondsToSelector:@selector(hasTrack)] ? [mc hasTrack] : NO;
    self.isPlaying = [mc respondsToSelector:@selector(isPlaying)] ? [mc isPlaying] : NO;
    [self applyMediaToPill];
}

- (NSTimeInterval)currentEstimatedElapsed {
    NSTimeInterval base = self.mediaBaseElapsed;
    if (self.isPlaying && self.mediaTimestamp) {
        base += MAX(0.0, [[NSDate date] timeIntervalSinceDate:self.mediaTimestamp]);
    }
    if (self.mediaDuration > 0.5) return MIN(self.mediaDuration, MAX(0.0, base));
    return MAX(0.0, base);
}

- (void)applyMediaToPill {
    if (self.isPlaying) self.isTempDismissed = NO;
    [self.pillView updateMediaTitle:self.mediaTitle
                             artist:self.mediaArtist
                            artwork:self.mediaArtwork
                          isPlaying:self.isPlaying
                            elapsed:[self currentEstimatedElapsed]
                           duration:self.mediaDuration
                          routeName:self.currentAudioRouteName];
    if (!self.showingTransient) {
        BOOL keepStatic = (self.overlayCardMode == KZIslandModeExpandedMusic && self.pillView.currentMode == KZIslandModeExpandedMusic);
        if (!keepStatic) {
            [self updatePresentationAnimated:YES];
        }
    }
}

#pragma mark - Volume & Brightness HUD (3-Layer Bulletproof Fix)

- (void)handleVolumeNotification:(NSNotification *)note {
    NSDictionary *ui = note.userInfo;
    if (!ui) return;
    NSString *reason = ui[@"AVSystemController_AudioVolumeChangeReasonNotificationParameter"];
    if (reason && [reason isEqualToString:@"RouteChange"]) return;
    NSNumber *volNum = ui[@"AVSystemController_AudioVolumeNotificationParameter"];
    if (volNum) {
        [self handleHardwareVolume:volNum.floatValue];
    }
}

- (void)handleHardwareVolumeButtonDelta {
    float vol = [self queryCurrentSystemVolume];
    [self handleHardwareVolume:vol];
}

- (float)queryCurrentSystemVolume {
    float v = -1.0f;
    AVSystemController *avsc = KZSharedAVSystemController();
    if (avsc && [avsc respondsToSelector:@selector(getVolume:forCategory:)]) {
        if ([avsc getVolume:&v forCategory:@"Audio/Video"] && v >= 0.0f) return v;
    }
    return [AVAudioSession sharedInstance].outputVolume;
}

- (void)handleHardwareVolume:(float)volume {
    float clamped = MAX(0.0f, MIN(1.0f, volume));
    self.hasRecordedVolume = YES;
    self.lastVolume = clamped;

    if (![KZIslandPrefs sharedPrefs].volumeHUDEnabled) return;

    dispatch_async(dispatch_get_main_queue(), ^{
        [self.pillView configureVolume:clamped muted:(clamped <= 0.005f)];
        [self showTransientMode:KZIslandModeVolumeHUD duration:1.9];
    });
}

- (void)handleBrightnessDidChange {
    float b = (float)[UIScreen mainScreen].brightness;
    // Ignore automatic backlight ramp on screen wake / lock / unlock!
    if (self.isLocked || b <= 0.005f || (CACurrentMediaTime() - self.lastUnlockTime) < 1.5) {
        self.lastBrightness = b;
        self.hasRecordedBrightness = YES;
        return;
    }
    if (self.hasRecordedBrightness && fabsf(b - self.lastBrightness) < 0.015f) return;
    self.lastBrightness = b;
    self.hasRecordedBrightness = YES;

    if (![KZIslandPrefs sharedPrefs].brightnessHUDEnabled) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.pillView configureBrightness:b];
        [self showTransientMode:KZIslandModeBrightnessHUD duration:1.6];
    });
}

#pragma mark - System Event Handlers

- (void)handleBatteryStateChanged {
    UIDevice *dev = [UIDevice currentDevice];
    UIDeviceBatteryState state = dev.batteryState;
    if (state == self.lastBatteryState) return;
    self.lastBatteryState = state;
    [self updateClock];
    if (![KZIslandPrefs sharedPrefs].chargingNoticeEnabled) return;

    int pct = (int)llroundf(MAX(0.0f, dev.batteryLevel) * 100.0f);
    NSString *pctText = (dev.batteryLevel >= 0) ? [NSString stringWithFormat:@"%d%%", pct] : @"";

    if (state == UIDeviceBatteryStateCharging) {
        [self triggerHapticLight];
        [self showNoticeSymbol:@"bolt.fill" color:[UIColor systemGreenColor] title:@"Đang sạc" subtitle:pctText];
    } else if (state == UIDeviceBatteryStateFull) {
        [self showNoticeSymbol:@"battery.100" color:[UIColor systemGreenColor] title:@"Pin đã đầy" subtitle:@"100%"];
    }
}

- (void)handleBatteryLevelChanged {
    [self updateClock];
    if (![KZIslandPrefs sharedPrefs].lowBatteryNoticeEnabled) return;
    UIDevice *dev = [UIDevice currentDevice];
    if (dev.batteryState == UIDeviceBatteryStateCharging || dev.batteryLevel < 0) return;

    int pct = (int)llroundf(dev.batteryLevel * 100.0f);
    if ((pct == 20 || pct == 10) && pct < self.lastBatteryWarningLevel) {
        self.lastBatteryWarningLevel = pct;
        [self showNoticeSymbol:@"battery.0" color:[UIColor systemRedColor] title:@"Pin yếu" subtitle:[NSString stringWithFormat:@"%d%%", pct]];
    } else if (pct > 25) {
        self.lastBatteryWarningLevel = 100;
    }
}

- (void)handleLowPowerModeChanged {
    BOOL enabled = [NSProcessInfo processInfo].lowPowerModeEnabled;
    if (enabled == self.lastLowPowerMode) return;
    self.lastLowPowerMode = enabled;
    if (![KZIslandPrefs sharedPrefs].lowPowerNoticeEnabled) return;

    [self showNoticeSymbol:(enabled ? @"battery.25" : @"battery.75")
                     color:(enabled ? [UIColor systemYellowColor] : [UIColor systemGreenColor])
                     title:@"Nguồn điện thấp"
                  subtitle:(enabled ? @"Bật" : @"Tắt")];
}

- (void)handleRingerMuted:(BOOL)muted {
    NSTimeInterval now = CACurrentMediaTime();
    if (muted == self.lastMuted && (now - self.lastRingerEventTime) < 0.35) return;
    self.lastRingerEventTime = now;
    self.lastMuted = muted;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![KZIslandPrefs sharedPrefs].ringerNoticeEnabled) return;
        [self triggerHapticLight];
        [self showNoticeSymbol:(muted ? @"bell.slash.fill" : @"bell.fill")
                         color:(muted ? [UIColor systemRedColor] : [UIColor whiteColor])
                         title:(muted ? @"Im lặng" : @"Chuông")
                      subtitle:@"Bật"];
    });
}

- (void)handleAirplaneModeChanged:(BOOL)enabled {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![KZIslandPrefs sharedPrefs].airplaneNoticeEnabled) return;
        [self showNoticeSymbol:@"airplane"
                         color:(enabled ? [UIColor systemOrangeColor] : [UIColor colorWithWhite:0.8 alpha:1.0])
                         title:@"Chế độ máy bay"
                      subtitle:(enabled ? @"Bật" : @"Tắt")];
    });
}

- (void)handleFocusChanged:(BOOL)enabled {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![KZIslandPrefs sharedPrefs].focusNoticeEnabled) return;
        [self showNoticeSymbol:(enabled ? @"moon.fill" : @"moon")
                         color:(enabled ? [UIColor systemIndigoColor] : [UIColor colorWithWhite:0.78 alpha:1.0])
                         title:@"Tập trung"
                      subtitle:(enabled ? @"Bật" : @"Tắt")];
    });
}

- (void)handleFlashlightLevelChanged:(NSUInteger)level {
    if (self.isApplyingFlashlightCommand) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (level == 0) {
            // Always guarantee hardware torch is released if system turns it off
            [self applyAVCaptureTorchBrightness:0.0f];
        } else if (CACurrentMediaTime() - self.lastFlashlightDragTime < 0.30) {
            return;
        }
        BOOL wasOn = (self.flashlightLevel > 0);
        BOOL nowOn = (level > 0);
        if (level == self.flashlightLevel) return;
        self.flashlightLevel = level;
        [self.pillView updateIndicatorsWithFlashlightOn:nowOn recording:self.screenRecording];
        [self.pillView configureFlashlightLevel:level animated:YES];

        // iOS 26 signature Flashlight Beam Card when turned ON!
        if (nowOn && !wasOn && [KZIslandPrefs sharedPrefs].flashlightBeamCardEnabled) {
            self.overlayCardMode = KZIslandModeFlashlightCard;
            self.showingTransient = NO;
            [self updatePresentationAnimated:YES];
            return;
        }
        if (!nowOn && self.overlayCardMode == KZIslandModeFlashlightCard) {
            self.overlayCardMode = KZIslandModeIdle;
            [self updatePresentationAnimated:YES];
            return;
        }
        if ([KZIslandPrefs sharedPrefs].flashlightNoticeEnabled && (wasOn != nowOn)) {
            [self showNoticeSymbol:(nowOn ? @"flashlight.on.fill" : @"flashlight.off.fill")
                             color:(nowOn ? [UIColor colorWithRed:1.0 green:0.86 blue:0.35 alpha:1.0] : [UIColor colorWithWhite:0.78 alpha:1.0])
                             title:@"Đèn pin"
                          subtitle:(nowOn ? @"Bật" : @"Tắt")];
        } else {
            [self updatePresentationAnimated:YES];
        }
    });
}

- (void)handleAudioRouteChanged:(NSNotification *)note {
    [self refreshAudioRouteName];
    if (![KZIslandPrefs sharedPrefs].audioRouteNoticeEnabled) return;
    NSNumber *reasonNum = note.userInfo[AVAudioSessionRouteChangeReasonKey];
    if (!reasonNum || reasonNum.unsignedIntegerValue != AVAudioSessionRouteChangeReasonNewDeviceAvailable) return;

    dispatch_async(dispatch_get_main_queue(), ^{
        AVAudioSessionPortDescription *outPort = [AVAudioSession sharedInstance].currentRoute.outputs.firstObject;
        NSString *name = outPort.portName ?: @"Thiết bị âm thanh";
        NSString *sym = [name.lowercaseString containsString:@"airpod"] ? @"airpodspro" : @"headphones";
        [self showNoticeSymbol:sym color:[UIColor systemCyanColor] title:name subtitle:@"Đã kết nối"];
    });
}

- (void)handleScreenCaptureChanged {
    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL rec = [UIScreen mainScreen].isCaptured;
        self.screenRecording = rec;
        [self.pillView updateIndicatorsWithFlashlightOn:(self.flashlightLevel > 0) recording:rec];
        if (rec && [KZIslandPrefs sharedPrefs].screenRecordingIndicatorEnabled) {
            [self showNoticeSymbol:@"record.circle.fill" color:[UIColor systemRedColor] title:@"Ghi màn hình" subtitle:@"Đang bật"];
        } else {
            [self updatePresentationAnimated:YES];
        }
    });
}

- (void)handlePasteboardChanged {
    if (![KZIslandPrefs sharedPrefs].clipboardNoticeEnabled) return;
    NSInteger count = [UIPasteboard generalPasteboard].changeCount;
    if (count == self.lastPasteboardCount) return;
    self.lastPasteboardCount = count;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self showNoticeSymbol:@"doc.on.clipboard.fill" color:[UIColor systemCyanColor] title:@"Đã sao chép" subtitle:@""];
    });
}

- (NSUInteger)realDeviceLockState {
    Class cls = NSClassFromString(@"SBLockStateAggregator");
    if (cls && [cls respondsToSelector:@selector(sharedInstance)]) {
        SBLockStateAggregator *agg = (SBLockStateAggregator *)[cls sharedInstance];
        if (agg && [agg respondsToSelector:@selector(lockState)]) {
            return [agg lockState];
        }
    }
    return 0;
}

- (void)showTouchIDUnlockNoticeIfNeeded {
    NSTimeInterval now = CACurrentMediaTime();
    if ((now - self.lastTouchIDNoticeTime) < 1.8) return;
    self.lastTouchIDNoticeTime = now;
    if ([KZIslandPrefs sharedPrefs].touchIDNoticeEnabled) {
        [self showNoticeSymbol:@"touchid" color:[UIColor systemGreenColor] title:@"Đã mở khoá" subtitle:@"Touch ID"];
    }
}

- (void)handleAuthStateChanged:(BOOL)isAuthenticated {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!isAuthenticated) {
            // Truly unauthenticated (locked with passcode/Touch ID) — never triggered by NC swipe!
            self.deviceWasUnauthenticated = YES;
            return;
        }
        // Became authenticated: if CoverSheet is already gone show now; otherwise wait for _setUILocked:NO
        if (self.deviceWasUnauthenticated && !self.isLocked) {
            self.deviceWasUnauthenticated = NO;
            self.lastUnlockTime = CACurrentMediaTime();
            [self showTouchIDUnlockNoticeIfNeeded];
        }
    });
}

- (void)handleLockStateChanged:(BOOL)locked {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSUInteger lockState = [self realDeviceLockState];
        BOOL passcodeLockedNow = ((lockState & 2) != 0);

        self.isLocked = locked;
        self.lastBrightness = (float)[UIScreen mainScreen].brightness;
        self.hasRecordedBrightness = YES;

        if (locked) {
            if (passcodeLockedNow) {
                self.deviceWasUnauthenticated = YES;
            }
            if (!self.hasIncomingCall) {
                self.overlayCardMode = KZIslandModeIdle;
            }
        } else {
            self.lastUnlockTime = CACurrentMediaTime();
        }
        [self updatePresentationAnimated:NO];

        // ONLY show Touch ID when device truly transitioned from unauthenticated -> authenticated!
        // Pulling Notification Center down/up keeps the device authenticated, so it NEVER triggers here.
        if (!locked && self.deviceWasUnauthenticated && !passcodeLockedNow) {
            self.deviceWasUnauthenticated = NO;
            [self showTouchIDUnlockNoticeIfNeeded];
        }
    });
}

- (void)handleOrientationChanged {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self checkOrientation];
        [self updatePresentationAnimated:YES];
    });
}

- (void)checkOrientation {
    UIWindowScene *scene = [self findActiveWindowScene];
    self.isLandscape = scene ? UIInterfaceOrientationIsLandscape(scene.interfaceOrientation)
                             : (CGRectGetWidth([UIScreen mainScreen].bounds) > CGRectGetHeight([UIScreen mainScreen].bounds));
}

- (void)handleScreenshot {
    if (self.isTakingOwnScreenshot) return;
    if (![KZIslandPrefs sharedPrefs].hideInScreenshots) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.pillView.alpha = 0.0;
        self.cameraBubbleView.alpha = 0.0;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self updatePresentationAnimated:YES];
        });
    });
}

- (NSString *)displayNameForCall:(TUCall *)call fallback:(NSString *)fallback {
    if (!call) return fallback;
    NSString *name = ([call respondsToSelector:@selector(displayName)] ? call.displayName : nil)
                     ?: ([call respondsToSelector:@selector(displayFirstName)] ? call.displayFirstName : nil);
    return (name.length > 0) ? name : fallback;
}

- (void)checkActiveCall {
    if (![KZIslandPrefs sharedPrefs].callIndicatorEnabled) {
        if (self.hasActiveCall || self.hasIncomingCall) {
            self.hasActiveCall = NO;
            self.hasIncomingCall = NO;
            self.incomingCallObj = nil;
            [self updatePresentationAnimated:YES];
        }
        return;
    }
    Class tcCls = NSClassFromString(@"TUCallCenter");
    if (!tcCls || ![tcCls respondsToSelector:@selector(sharedInstance)]) return;
    TUCallCenter *center = (TUCallCenter *)[tcCls sharedInstance];
    if (!center) return;

    TUCall *incoming = nil;
    if ([center respondsToSelector:@selector(incomingCall)]) {
        incoming = [center incomingCall];
    }
    if (!incoming && [center respondsToSelector:@selector(currentCalls)]) {
        NSArray<TUCall *> *calls = [center currentCalls];
        if ([calls isKindOfClass:[NSArray class]]) {
            for (TUCall *c in calls) {
                if ([c respondsToSelector:@selector(status)] && c.status == 4) {
                    incoming = c;
                    break;
                }
            }
        }
    }

    TUCall *front = ([center respondsToSelector:@selector(frontmostCall)]) ? [center frontmostCall] : nil;
    if (!incoming && front && [front respondsToSelector:@selector(status)] && front.status == 4) {
        incoming = front;
    }

    if (incoming) {
        NSString *name = [self displayNameForCall:incoming fallback:@"Cuộc gọi đến"];
        BOOL changed = (!self.hasIncomingCall || self.incomingCallObj != incoming);
        self.hasIncomingCall = YES;
        self.hasActiveCall = NO;
        self.incomingCallObj = incoming;
        self.incomingCallName = name;
        self.showingTransient = NO;
        [self.pillView configureIncomingCallWithName:name];
        if (changed) {
            [self triggerHapticMedium];
            [self updatePresentationAnimated:YES];
        }
        return;
    }

    if (front && (![front respondsToSelector:@selector(status)] || (front.status != 5 && front.status != 6))) {
        NSString *name = [self displayNameForCall:front fallback:@"Cuộc gọi"];
        NSTimeInterval dur = [front respondsToSelector:@selector(callDuration)] ? front.callDuration : 0;
        BOOL changed = (!self.hasActiveCall || self.hasIncomingCall);
        self.hasIncomingCall = NO;
        self.incomingCallObj = nil;
        self.hasActiveCall = YES;
        self.activeCallName = name;
        self.activeCallDuration = dur;
        [self.pillView configureActiveCallWithName:name durationText:KZFormatCallTime(dur)];
        if (changed) [self updatePresentationAnimated:YES];
        return;
    }

    if (self.hasActiveCall || self.hasIncomingCall) {
        self.hasActiveCall = NO;
        self.hasIncomingCall = NO;
        self.incomingCallObj = nil;
        [self updatePresentationAnimated:YES];
    }
}

- (BOOL)shouldSuppressStockVolumeHUD {
    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];
    return p.enabled && p.volumeHUDEnabled && p.hideStockVolumeHUD;
}

- (BOOL)shouldSuppressStockRingerHUD {
    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];
    return p.enabled && p.ringerNoticeEnabled && p.hideStockRingerHUD;
}

- (BOOL)shouldSuppressStockCallBanner {
    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];
    return p.enabled && p.callIndicatorEnabled && p.hideStockCallBanner;
}

#pragma mark - Auto-Hide During App Notification Banners

- (BOOL)isIgnoredBannerPresentable:(id)presentable {
    if (!presentable) return NO;
    NSString *cls = NSStringFromClass([presentable class]);
    if (!cls) return NO;
    if ([cls containsString:@"InCall"] ||
        [cls containsString:@"Ringer"] ||
        [cls containsString:@"Volume"] ||
        [cls containsString:@"HUD"]) {
        return YES;
    }
    return NO;
}

- (void)restoreIslandAfterBannersIfNeeded {
    if (!self.bannerActive) return;
    self.bannerActive = NO;
    [self.activeBanners removeAllObjects];
    BOOL wasHidden = self.window.hidden;
    [self updatePresentationAnimated:!wasHidden];
    if (wasHidden && !self.window.hidden && [KZIslandPrefs sharedPrefs].enabled) {
        CGFloat finalPillAlpha = self.pillView.alpha;
        CGFloat finalCamAlpha = self.cameraBubbleView.alpha;
        self.pillView.alpha = 0.0;
        self.cameraBubbleView.alpha = 0.0;
        self.splitBubbleButton.alpha = 0.0;
        [UIView animateWithDuration:0.24
                              delay:0.0
                            options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                         animations:^{
            self.pillView.alpha = finalPillAlpha;
            self.cameraBubbleView.alpha = finalCamAlpha;
            self.splitBubbleButton.alpha = 1.0;
        } completion:nil];
    }
}

- (void)handleNotificationBannerWillPresent:(id)presentable manager:(id)manager {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (manager) self.bannerManagerRef = manager;
        if (presentable && [self isIgnoredBannerPresentable:presentable]) return;
        if (self.hasIncomingCall) return;
        if (![KZIslandPrefs sharedPrefs].hideDuringNotifications) return;

        if (presentable) {
            [self.activeBanners addObject:presentable];
        }
        self.bannerLastEventTime = CACurrentMediaTime();
        if (!self.bannerActive) {
            self.bannerActive = YES;
            [self updatePresentationAnimated:YES];
        }
    });
}

- (void)handleNotificationBannerWillDismiss:(id)presentable manager:(id)manager {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (manager) self.bannerManagerRef = manager;
        if (presentable) {
            [self.activeBanners removeObject:presentable];
        }
        self.bannerLastEventTime = CACurrentMediaTime();

        BOOL managerStillPresenting = NO;
        if (manager && [manager respondsToSelector:@selector(isPresentingBanner)]) {
            BOOL (*isPresFn)(id, SEL) = (BOOL (*)(id, SEL))objc_msgSend;
            managerStillPresenting = isPresFn(manager, @selector(isPresentingBanner));
        }
        if (self.activeBanners.count == 0 && !managerStillPresenting) {
            [self restoreIslandAfterBannersIfNeeded];
        }
    });
}

- (void)handleAllNotificationBannersDismissed:(id)manager {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (manager) self.bannerManagerRef = manager;
        self.bannerLastEventTime = CACurrentMediaTime();
        [self restoreIslandAfterBannersIfNeeded];
    });
}

#pragma mark - Actions & Gestures

- (void)toggleExpanded {
    if (!self.hasMedia) return;
    self.showingTransient = NO;
    self.overlayCardMode = (self.overlayCardMode == KZIslandModeExpandedMusic) ? KZIslandModeIdle : KZIslandModeExpandedMusic;
    [self triggerHapticLight];
    [self updatePresentationAnimated:YES];
}

- (void)performGestureAction:(KZIslandGestureAction)action {
    switch (action) {
        case KZIslandGestureActionNone:
            break;
        case KZIslandGestureActionExpandCollapse:
            if (self.showingTransient) [self dismissTransient];
            else if (self.timerRunning) {
                self.overlayCardMode = (self.overlayCardMode == KZIslandModeTimerExpanded) ? KZIslandModeIdle : KZIslandModeTimerExpanded;
                [self updatePresentationAnimated:YES];
            } else if (self.hasMedia && [KZIslandPrefs sharedPrefs].nowPlayingEnabled) {
                [self toggleExpanded];
            } else if (self.hasActiveCall) {
                [self launchApp:@"com.apple.mobilephone"];
            }
            break;
        case KZIslandGestureActionOpenApp:
            [self openNowPlayingApp];
            break;
        case KZIslandGestureActionToggleFlashlight:
            [self toggleFlashlight];
            break;
        case KZIslandGestureActionPlayPause:
            [self islandPillDidTapPlayPause];
            break;
        case KZIslandGestureActionNextTrack:
            [self islandPillDidTapNext];
            break;
        case KZIslandGestureActionOpenSettings:
            [self launchApp:@"com.apple.Preferences"];
            break;
        case KZIslandGestureActionQuickActions:
            self.showingTransient = NO;
            self.overlayCardMode = (self.overlayCardMode == KZIslandModeQuickActions) ? KZIslandModeIdle : KZIslandModeQuickActions;
            [self triggerHapticLight];
            [self updatePresentationAnimated:YES];
            break;
        case KZIslandGestureActionFlashlightCard:
            self.showingTransient = NO;
            [self.pillView configureFlashlightLevel:self.flashlightLevel animated:NO];
            self.overlayCardMode = (self.overlayCardMode == KZIslandModeFlashlightCard) ? KZIslandModeIdle : KZIslandModeFlashlightCard;
            [self triggerHapticMedium];
            [self updatePresentationAnimated:YES];
            break;
        case KZIslandGestureActionQuickTimer:
            self.showingTransient = NO;
            self.overlayCardMode = (self.overlayCardMode == KZIslandModeTimerExpanded) ? KZIslandModeIdle : KZIslandModeTimerExpanded;
            [self triggerHapticLight];
            [self updatePresentationAnimated:YES];
            break;
        case KZIslandGestureActionScreenshot:
            [self takeScreenshot];
            break;
    }
}

- (void)takeScreenshot {
    if (self.isTakingOwnScreenshot) return;
    self.isTakingOwnScreenshot = YES;
    [self triggerHapticLight];
    self.showingTransient = NO;
    self.overlayCardMode = KZIslandModeIdle;
    self.dismissBackdrop.hidden = YES;
    self.window.hidden = YES;

    __weak typeof(self) weakSelf = self;
    __block BOOL restored = NO;
    void (^restoreWindow)(void) = ^{
        if (restored) return;
        restored = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            self.isTakingOwnScreenshot = NO;
            [self updatePresentationAnimated:NO];
        });
    };

    // Wait briefly so Quick Actions disappears completely from the captured framebuffer
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @try {
            SpringBoard *sb = (SpringBoard *)[UIApplication sharedApplication];
            BOOL triggered = NO;

            // Primary iOS 11–26 API (same call used by AssistiveTouch & VoiceOver!)
            if (sb && [sb respondsToSelector:@selector(_takeScreenshotAndEdit:)]) {
                [sb _takeScreenshotAndEdit:YES];
                triggered = YES;
            } else if (sb && [sb respondsToSelector:@selector(takeScreenshotAndEdit:)]) {
                [sb takeScreenshotAndEdit:YES];
                triggered = YES;
            } else if (sb && [sb respondsToSelector:@selector(takeScreenshot)]) {
                [sb takeScreenshot];
                triggered = YES;
            }

            // Secondary iOS 10–18 API via SBScreenshotManager
            if (!triggered && sb && [sb respondsToSelector:@selector(screenshotManager)]) {
                SBScreenshotManager *mgr = [sb screenshotManager];
                if (mgr && [mgr respondsToSelector:@selector(saveScreenshotsWithCompletion:)]) {
                    [mgr saveScreenshotsWithCompletion:^{
                        restoreWindow();
                    }];
                    triggered = YES;
                } else if (mgr && [mgr respondsToSelector:@selector(saveScreenshots)]) {
                    [mgr saveScreenshots];
                    triggered = YES;
                }
            }

            // Legacy iOS <= 9 fallback
            if (!triggered) {
                Class ssCls = NSClassFromString(@"SBScreenShotter");
                if (ssCls && [ssCls respondsToSelector:@selector(sharedInstance)]) {
                    SBScreenShotter *shotter = (SBScreenShotter *)[ssCls sharedInstance];
                    if (shotter && [shotter respondsToSelector:@selector(saveScreenshot:)]) {
                        [shotter saveScreenshot:YES];
                    }
                }
            }
        } @catch (__unused NSException *e) {}

        // Guarantee island reappears even if callback didn't fire
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.65 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            restoreWindow();
        });
    });
}

- (void)handleSingleTap {
    if (self.hasIncomingCall) return;
    if (self.showingTransient) {
        [self dismissTransient];
        return;
    }
    if ([self isExpandedCardMode:self.overlayCardMode]) return;
    [self performGestureAction:[KZIslandPrefs sharedPrefs].singleTapAction];
}

- (void)handleDoubleTap {
    if (self.hasIncomingCall) return;
    [self triggerHapticLight];
    [self performGestureAction:[KZIslandPrefs sharedPrefs].doubleTapAction];
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)gr {
    if (self.hasIncomingCall) return;
    if (gr.state != UIGestureRecognizerStateBegan) return;
    [self triggerHapticMedium];
    [self performGestureAction:[KZIslandPrefs sharedPrefs].longPressAction];
}

- (void)handleSwipeLeft {
    if (self.hasIncomingCall) return;
    if (![KZIslandPrefs sharedPrefs].swipeTracksEnabled || !self.hasMedia) return;
    [self islandPillDidTapNext];
}

- (void)handleSwipeRight {
    if (self.hasIncomingCall) return;
    if (![KZIslandPrefs sharedPrefs].swipeTracksEnabled || !self.hasMedia) return;
    [self islandPillDidTapPrevious];
}

- (void)handleSwipeUp {
    if (self.hasIncomingCall) return;
    if (![KZIslandPrefs sharedPrefs].swipeUpDismissEnabled) return;
    [self triggerHapticLight];
    if (self.showingTransient) {
        [self dismissTransient];
    } else if ([self isExpandedCardMode:self.overlayCardMode]) {
        self.overlayCardMode = KZIslandModeIdle;
        [self updatePresentationAnimated:YES];
    } else if ([KZIslandPrefs sharedPrefs].idleStyle == KZIslandIdleStyleAutoHide) {
        self.isTempDismissed = YES;
        [self updatePresentationAnimated:YES];
    }
}

- (void)handleBackdropTap {
    if ([self isExpandedCardMode:self.overlayCardMode]) {
        self.overlayCardMode = KZIslandModeIdle;
        [self updatePresentationAnimated:YES];
    }
}

- (void)handleSplitBubbleTap {
    [self triggerHapticLight];
    if (self.splitBubbleKind == 1) {
        [self performGestureAction:KZIslandGestureActionFlashlightCard];
    } else if (self.splitBubbleKind == 2) {
        [self performGestureAction:KZIslandGestureActionQuickTimer];
    }
}

#pragma mark - Helpers

- (BOOL)isHardwareTorchActive {
    AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (device && [device hasTorch] && (device.isTorchActive || device.torchMode == AVCaptureTorchModeOn)) {
        return YES;
    }
    return NO;
}

- (NSUInteger)currentFlashlightLevel {
    NSUInteger sbLevel = 0;
    Class cls = NSClassFromString(@"SBUIFlashlightController");
    if (cls && [cls respondsToSelector:@selector(sharedInstance)]) {
        SBUIFlashlightController *ctrl = (SBUIFlashlightController *)[cls sharedInstance];
        if (ctrl && [ctrl respondsToSelector:@selector(level)]) {
            sbLevel = [ctrl level];
        }
    }
    if (sbLevel == 0 && [self isHardwareTorchActive]) {
        return MAX(1, self.flashlightLevel);
    }
    return sbLevel;
}

- (void)applyAVCaptureTorchBrightness:(float)brightness {
    AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (!device || ![device hasTorch]) return;
    NSError *err = nil;
    if ([device lockForConfiguration:&err]) {
        if (brightness <= 0.01f) {
            if ([device isTorchModeSupported:AVCaptureTorchModeOff]) {
                [device setTorchMode:AVCaptureTorchModeOff];
            }
        } else {
            float clamped = MAX(0.05f, MIN(1.0f, brightness));
            [device setTorchModeOnWithLevel:clamped error:nil];
        }
        [device unlockForConfiguration];
    }
}

- (void)forceTurnFlashlightOff {
    self.isApplyingFlashlightCommand = YES;
    self.lastFlashlightDragTime = 0;
    self.flashlightLevel = 0;

    // 1) Release AVCaptureDevice hardware torch unconditionally
    [self applyAVCaptureTorchBrightness:0.0f];

    // 2) Turn off SpringBoard SBUIFlashlightController via BOTH selectors
    Class cls = NSClassFromString(@"SBUIFlashlightController");
    if (cls && [cls respondsToSelector:@selector(sharedInstance)]) {
        SBUIFlashlightController *ctrl = (SBUIFlashlightController *)[cls sharedInstance];
        if (ctrl) {
            if ([ctrl respondsToSelector:@selector(setLevel:withReason:)]) {
                [ctrl setLevel:0 withReason:@"KZIsland"];
            }
            if ([ctrl respondsToSelector:@selector(turnFlashlightOffForReason:)]) {
                [ctrl turnFlashlightOffForReason:@"KZIsland"];
            }
        }
    }

    // Double-check release after short tick in case SpringBoard held AVFlashlight
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self applyAVCaptureTorchBrightness:0.0f];
        self.isApplyingFlashlightCommand = NO;
    });

    [self.pillView configureFlashlightLevel:0 animated:YES];
    [self.pillView updateIndicatorsWithFlashlightOn:NO recording:self.screenRecording];
    if (self.overlayCardMode == KZIslandModeFlashlightCard) {
        self.overlayCardMode = KZIslandModeIdle;
        [self updatePresentationAnimated:YES];
    }
}

- (void)setHardwareFlashlightBrightness:(float)brightness level:(NSUInteger)level {
    if (brightness <= 0.01f || level == 0) {
        [self forceTurnFlashlightOff];
        return;
    }

    NSUInteger prevLevel = self.flashlightLevel;
    NSUInteger newLevel = MAX(1, MIN(4, level));
    self.lastFlashlightDragTime = CACurrentMediaTime();
    self.flashlightLevel = newLevel;

    // Smooth continuous hardware LED dimming on iPhone 7
    self.isApplyingFlashlightCommand = YES;
    [self applyAVCaptureTorchBrightness:brightness];

    // Only notify SBUIFlashlightController when discrete step changes (avoids locking!)
    if (newLevel != prevLevel) {
        Class cls = NSClassFromString(@"SBUIFlashlightController");
        if (cls && [cls respondsToSelector:@selector(sharedInstance)]) {
            SBUIFlashlightController *ctrl = (SBUIFlashlightController *)[cls sharedInstance];
            if (ctrl && [ctrl respondsToSelector:@selector(setLevel:withReason:)]) {
                [ctrl setLevel:newLevel withReason:@"KZIsland"];
            }
        }
    }
    self.isApplyingFlashlightCommand = NO;
    [self.pillView updateIndicatorsWithFlashlightOn:YES recording:self.screenRecording];
}

- (void)setHardwareFlashlightLevel:(NSUInteger)level {
    if (level == 0) {
        [self forceTurnFlashlightOff];
        return;
    }
    float bri = (float)MIN(4, level) / 4.0f;
    [self setHardwareFlashlightBrightness:bri level:level];
}

- (void)toggleFlashlight {
    BOOL isOn = [self isHardwareTorchActive] || ([self currentFlashlightLevel] > 0) || (self.flashlightLevel > 0);
    if (isOn) {
        [self forceTurnFlashlightOff];
    } else {
        [self setHardwareFlashlightBrightness:0.55f level:2];
        [self.pillView configureFlashlightLevel:self.flashlightLevel animated:YES];
    }
}

- (void)openNowPlayingApp {
    Class cls = NSClassFromString(@"SBMediaController");
    if (!cls) return;
    SBMediaController *mc = (SBMediaController *)[cls sharedInstance];
    if (!mc || ![mc respondsToSelector:@selector(nowPlayingApplication)]) return;
    SBApplication *app = [mc nowPlayingApplication];
    if (app && app.bundleIdentifier.length > 0) [self launchApp:app.bundleIdentifier];
}

- (void)launchApp:(NSString *)bundleID {
    if (!bundleID.length) return;
    UIApplication *sb = [UIApplication sharedApplication];
    if ([sb respondsToSelector:@selector(launchApplicationWithIdentifier:suspended:)]) {
        [(SpringBoard *)sb launchApplicationWithIdentifier:bundleID suspended:NO];
    }
}

- (void)triggerHapticLight {
    if (![KZIslandPrefs sharedPrefs].hapticEnabled) return;
    UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [gen impactOccurred];
}

- (void)triggerHapticMedium {
    if (![KZIslandPrefs sharedPrefs].hapticEnabled) return;
    UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [gen impactOccurred];
}

#pragma mark - KZIslandPillViewDelegate

- (void)islandPillDidTapPlayPause {
    [self triggerHapticLight];
    self.lastMediaTapTime = CACurrentMediaTime();

    BOOL newState = !self.isPlaying;
    self.isPlaying = newState;
    if (newState) {
        self.isTempDismissed = NO;
        if (!self.hasMedia) {
            if (self.mediaTitle.length > 0 || self.mediaArtist.length > 0 || self.hasRealArtwork) {
                self.hasMedia = YES;
            } else {
                Class mcCls = NSClassFromString(@"SBMediaController");
                SBMediaController *mc = mcCls ? (SBMediaController *)[mcCls sharedInstance] : nil;
                if (mc && [mc respondsToSelector:@selector(hasTrack)] && [mc hasTrack]) {
                    self.hasMedia = YES;
                }
            }
        }
    }
    [self.pillView updatePlayingStateOnly:newState];

    KZLoadMediaRemote();
    if (fn_MRSendCommand) {
        fn_MRSendCommand(kKZMRTogglePlayPause, nil);
    } else {
        Class cls = NSClassFromString(@"SBMediaController");
        SBMediaController *mc = cls ? (SBMediaController *)[cls sharedInstance] : nil;
        if (mc && [mc respondsToSelector:@selector(togglePlayPauseForEventSource:)]) [mc togglePlayPauseForEventSource:0];
    }

    // Immediately show CompactMusic when resuming from Idle/collapsed state
    if (self.overlayCardMode != KZIslandModeExpandedMusic) {
        [self updatePresentationAnimated:YES];
    }

    // Guaranteed post-debounce reconciliation with MediaRemote so pill never gets stuck!
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.65 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.deferredMediaRefreshPending = NO;
        [self refreshMediaInfoWithArtwork:!self.hasRealArtwork];
    });
}

- (void)islandPillDidTapNext {
    [self triggerHapticLight];
    KZLoadMediaRemote();
    if (fn_MRSendCommand) {
        fn_MRSendCommand(kKZMRNextTrack, nil);
    } else {
        Class cls = NSClassFromString(@"SBMediaController");
        SBMediaController *mc = cls ? (SBMediaController *)[cls sharedInstance] : nil;
        if (mc && [mc respondsToSelector:@selector(changeTrack:eventSource:)]) [mc changeTrack:1 eventSource:0];
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self refreshMediaInfo];
    });
}

- (void)islandPillDidTapPrevious {
    [self triggerHapticLight];
    KZLoadMediaRemote();
    if (fn_MRSendCommand) {
        fn_MRSendCommand(kKZMRPreviousTrack, nil);
    } else {
        Class cls = NSClassFromString(@"SBMediaController");
        SBMediaController *mc = cls ? (SBMediaController *)[cls sharedInstance] : nil;
        if (mc && [mc respondsToSelector:@selector(changeTrack:eventSource:)]) [mc changeTrack:-1 eventSource:0];
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self refreshMediaInfo];
    });
}

- (void)islandPillDidTapArtwork {
    [self triggerHapticLight];
    [self openNowPlayingApp];
    self.overlayCardMode = KZIslandModeIdle;
    [self updatePresentationAnimated:YES];
}

- (void)islandPillDidSeekToFraction:(float)fraction {
    if (!fn_MRSetElapsed || self.mediaDuration <= 0.5) return;
    double target = (double)MAX(0.0f, MIN(1.0f, fraction)) * self.mediaDuration;
    fn_MRSetElapsed(target);
    self.mediaBaseElapsed = target;
    self.mediaTimestamp = [NSDate date];
    [self.pillView updateProgressElapsed:target duration:self.mediaDuration];
}

- (void)islandPillDidDragVolumeTo:(float)volume {
    float clamped = MAX(0.0f, MIN(1.0f, volume));
    AVSystemController *avsc = KZSharedAVSystemController();
    if (avsc && [avsc respondsToSelector:@selector(setVolumeTo:forCategory:)]) {
        [avsc setVolumeTo:clamped forCategory:@"Audio/Video"];
    }
    self.lastVolume = clamped;
    // Reset dismiss timer while dragging
    [self.noticeDismissTimer invalidate];
    self.noticeDismissTimer = [NSTimer scheduledTimerWithTimeInterval:1.8
                                                               target:self
                                                             selector:@selector(dismissTransient)
                                                             userInfo:nil
                                                              repeats:NO];
}

- (void)islandPillDidDragBrightnessTo:(float)brightness {
    float clamped = MAX(0.0f, MIN(1.0f, brightness));
    [UIScreen mainScreen].brightness = clamped;
    self.lastBrightness = clamped;
    [self.noticeDismissTimer invalidate];
    self.noticeDismissTimer = [NSTimer scheduledTimerWithTimeInterval:1.8
                                                               target:self
                                                             selector:@selector(dismissTransient)
                                                             userInfo:nil
                                                              repeats:NO];
}

- (void)islandPillDidChangeFlashlightBrightness:(float)brightness level:(NSUInteger)level {
    if (level != self.flashlightLevel) [self triggerHapticLight];
    [self setHardwareFlashlightBrightness:brightness level:level];
}

- (void)islandPillDidToggleFlashlight {
    [self triggerHapticMedium];
    [self toggleFlashlight];
}

- (void)islandPillDidRequestFlashlightOff {
    [self triggerHapticMedium];
    if ([self isHardwareTorchActive] || [self currentFlashlightLevel] > 0 || self.flashlightLevel > 0) {
        [self forceTurnFlashlightOff];
    } else {
        [self setHardwareFlashlightBrightness:0.55f level:2];
        [self.pillView configureFlashlightLevel:self.flashlightLevel animated:YES];
    }
}

- (void)islandPillDidRequestDismissFlashlight {
    if (self.overlayCardMode == KZIslandModeFlashlightCard) {
        [self triggerHapticLight];
        self.overlayCardMode = KZIslandModeIdle;
        [self updatePresentationAnimated:YES];
    }
}

- (void)islandPillDidStartQuickTimerSeconds:(NSTimeInterval)seconds {
    [self triggerHapticLight];
    self.timerTotal = seconds;
    self.timerRemaining = seconds;
    self.timerRunning = YES;
    self.timerPaused = NO;
    [self.pillView configureTimerRemaining:seconds total:seconds paused:NO];
    self.overlayCardMode = KZIslandModeIdle;
    [self updatePresentationAnimated:YES];
}

- (void)islandPillDidToggleTimerPause {
    [self triggerHapticLight];
    if (!self.timerRunning) return;
    self.timerPaused = !self.timerPaused;
    [self.pillView configureTimerRemaining:self.timerRemaining total:self.timerTotal paused:self.timerPaused];
}

- (void)islandPillDidCancelTimer {
    [self triggerHapticLight];
    self.timerRunning = NO;
    self.timerPaused = NO;
    self.timerRemaining = 0;
    self.overlayCardMode = KZIslandModeIdle;
    [self updatePresentationAnimated:YES];
}

- (void)islandPillDidTriggerQuickAction:(NSInteger)actionIndex {
    [self triggerHapticLight];
    switch (actionIndex) {
        case 0: // Flashlight Beam Card
            [self performGestureAction:KZIslandGestureActionFlashlightCard];
            break;
        case 1: // Timer
            [self performGestureAction:KZIslandGestureActionQuickTimer];
            break;
        case 2: // Toggle mute
            [self handleRingerMuted:!self.lastMuted];
            [self.pillView updateQuickActionStatesFlashlight:(self.flashlightLevel > 0)
                                                       muted:self.lastMuted
                                                timerRunning:self.timerRunning];
            break;
        case 3: // Screenshot
            [self takeScreenshot];
            break;
        case 4: // Settings
            self.overlayCardMode = KZIslandModeIdle;
            [self updatePresentationAnimated:YES];
            [self launchApp:@"com.apple.Preferences"];
            break;
    }
}

- (void)islandPillDidAnswerCall {
    [self triggerHapticMedium];
    TUCall *call = self.incomingCallObj;
    self.hasIncomingCall = NO;
    self.incomingCallObj = nil;
    Class tcCls = NSClassFromString(@"TUCallCenter");
    if (call && tcCls && [tcCls respondsToSelector:@selector(sharedInstance)]) {
        TUCallCenter *center = (TUCallCenter *)[tcCls sharedInstance];
        if (center && [center respondsToSelector:@selector(answerCall:)]) {
            [center answerCall:call];
        }
    }
    [self updatePresentationAnimated:YES];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self checkActiveCall];
    });
}

- (void)islandPillDidDeclineCall {
    [self triggerHapticMedium];
    TUCall *call = self.incomingCallObj;
    self.hasIncomingCall = NO;
    self.incomingCallObj = nil;
    Class tcCls = NSClassFromString(@"TUCallCenter");
    if (call && tcCls && [tcCls respondsToSelector:@selector(sharedInstance)]) {
        TUCallCenter *center = (TUCallCenter *)[tcCls sharedInstance];
        if (center && [center respondsToSelector:@selector(disconnectCall:)]) {
            [center disconnectCall:call];
        }
    }
    [self updatePresentationAnimated:YES];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self checkActiveCall];
    });
}

@end
