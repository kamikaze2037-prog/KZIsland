#import "KZIslandController.h"
#import "KZIslandHeaders.h"
#import "KZIslandPrefs.h"
#import "KZIslandWindow.h"
#import "KZIslandPillView.h"
#import <dlfcn.h>
#import <objc/message.h>

typedef void (*KZMRRegisterFn)(dispatch_queue_t);
typedef void (*KZMRGetInfoFn)(dispatch_queue_t, void (^)(CFDictionaryRef));
typedef void (*KZMRGetPlayingFn)(dispatch_queue_t, void (^)(Boolean));
typedef void (*KZMRSetElapsedFn)(double);

static KZMRRegisterFn fn_MRRegister = NULL;
static KZMRGetInfoFn fn_MRGetInfo = NULL;
static KZMRGetPlayingFn fn_MRGetPlaying = NULL;
static KZMRSetElapsedFn fn_MRSetElapsed = NULL;

static void KZLoadMediaRemote(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (handle) {
            fn_MRRegister = (KZMRRegisterFn)dlsym(handle, "MRMediaRemoteRegisterForNowPlayingNotifications");
            fn_MRGetInfo = (KZMRGetInfoFn)dlsym(handle, "MRMediaRemoteGetNowPlayingInfo");
            fn_MRGetPlaying = (KZMRGetPlayingFn)dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
            fn_MRSetElapsed = (KZMRSetElapsedFn)dlsym(handle, "MRMediaRemoteSetElapsedTime");
        }
    });
}

static NSString *KZFormatCallTime(NSTimeInterval seconds) {
    if (!isfinite(seconds) || seconds < 0) seconds = 0;
    NSInteger s = (NSInteger)floor(seconds);
    NSInteger mins = s / 60;
    NSInteger secs = s % 60;
    return [NSString stringWithFormat:@"%02ld:%02ld", (long)mins, (long)secs];
}

@interface KZIslandController () <KZIslandPillViewDelegate>

@property (nonatomic, strong) KZIslandWindow *window;
@property (nonatomic, strong) KZIslandRootViewController *rootVC;
@property (nonatomic, strong) UIButton *dismissBackdrop;
@property (nonatomic, strong) KZIslandPillView *pillView;

@property (nonatomic, strong) NSTimer *tickTimer;
@property (nonatomic, strong) NSTimer *noticeDismissTimer;
@property (nonatomic, strong) NSDateFormatter *clockFormatter;

@property (nonatomic, assign) BOOL started;
@property (nonatomic, assign) BOOL isExpanded;
@property (nonatomic, assign) BOOL isTempDismissed;
@property (nonatomic, assign) BOOL isLocked;
@property (nonatomic, assign) BOOL isLandscape;

@property (nonatomic, assign) BOOL hasMedia;
@property (nonatomic, assign) BOOL isPlaying;
@property (nonatomic, copy) NSString *mediaTitle;
@property (nonatomic, copy) NSString *mediaArtist;
@property (nonatomic, strong) UIImage *mediaArtwork;
@property (nonatomic, assign) NSTimeInterval mediaDuration;
@property (nonatomic, assign) NSTimeInterval mediaBaseElapsed;
@property (nonatomic, strong) NSDate *mediaTimestamp;

@property (nonatomic, assign) UIDeviceBatteryState lastBatteryState;
@property (nonatomic, assign) BOOL lastLowPowerMode;
@property (nonatomic, assign) BOOL flashlightOn;
@property (nonatomic, assign) BOOL screenRecording;
@property (nonatomic, assign) BOOL hasActiveCall;
@property (nonatomic, copy) NSString *activeCallName;
@property (nonatomic, assign) NSTimeInterval activeCallDuration;

@property (nonatomic, assign) BOOL showingTransient;
@property (nonatomic, assign) KZIslandMode transientMode;
@property (nonatomic, copy) NSString *lastNotifBundleID;
@property (nonatomic, assign) float lastVolume;
@property (nonatomic, assign) BOOL hasRecordedVolume;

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
        _lastVolume = 0.5f;
    }
    return self;
}

#pragma mark - Lifecycle

- (void)startIfNeeded {
    if (self.started) return;
    self.started = YES;

    dispatch_async(dispatch_get_main_queue(), ^{
        [self setupWindow];
        [self setupGestures];
        [self registerObservers];
        [self refreshSystemStates];
        [self updateClock];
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
                if (ws.activationState == UISceneActivationStateForegroundActive) {
                    return ws;
                }
            }
        }
        return fallback;
    }
    return nil;
}

- (void)setupWindow {
    UIWindowScene *scene = [self findActiveWindowScene];
    if (scene) {
        self.window = [[KZIslandWindow alloc] initWithWindowScene:scene];
    } else {
        self.window = [[KZIslandWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    }

    self.window.frame = [UIScreen mainScreen].bounds;
    self.window.backgroundColor = [UIColor clearColor];
    self.window.windowLevel = UIWindowLevelStatusBar + 100.0;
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

    self.pillView = [[KZIslandPillView alloc] initWithFrame:CGRectMake(127.5, 4.0, 120.0, 28.0)];
    self.pillView.delegate = self;
    [self.rootVC.view addSubview:self.pillView];

    self.window.interactiveView = self.pillView;
    self.window.hidden = NO;
}

- (void)setupGestures {
    UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleDoubleTap)];
    doubleTap.numberOfTapsRequired = 2;
    [self.pillView addGestureRecognizer:doubleTap];

    UITapGestureRecognizer *singleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleSingleTap)];
    singleTap.numberOfTapsRequired = 1;
    [singleTap requireGestureRecognizerToFail:doubleTap];
    [self.pillView addGestureRecognizer:singleTap];

    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
    longPress.minimumPressDuration = 0.45;
    [self.pillView addGestureRecognizer:longPress];

    UISwipeGestureRecognizer *swipeLeft = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(handleSwipeLeft)];
    swipeLeft.direction = UISwipeGestureRecognizerDirectionLeft;
    [self.pillView addGestureRecognizer:swipeLeft];

    UISwipeGestureRecognizer *swipeRight = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(handleSwipeRight)];
    swipeRight.direction = UISwipeGestureRecognizerDirectionRight;
    [self.pillView addGestureRecognizer:swipeRight];

    UISwipeGestureRecognizer *swipeUp = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(handleSwipeUp)];
    swipeUp.direction = UISwipeGestureRecognizerDirectionUp;
    [self.pillView addGestureRecognizer:swipeUp];
}

- (void)registerObservers {
    KZLoadMediaRemote();
    if (fn_MRRegister) {
        fn_MRRegister(dispatch_get_main_queue());
    }

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];

    [nc addObserver:self selector:@selector(handleMediaInfoDidChange)
               name:@"kMRMediaRemoteNowPlayingInfoDidChangeNotification" object:nil];
    [nc addObserver:self selector:@selector(handleMediaInfoDidChange)
               name:@"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification" object:nil];
    [nc addObserver:self selector:@selector(handleMediaInfoDidChange)
               name:@"kMRMediaRemoteNowPlayingApplicationDidChangeNotification" object:nil];

    [UIDevice currentDevice].batteryMonitoringEnabled = YES;
    self.lastBatteryState = [UIDevice currentDevice].batteryState;
    [nc addObserver:self selector:@selector(handleBatteryStateChanged)
               name:UIDeviceBatteryStateDidChangeNotification object:nil];

    self.lastLowPowerMode = [NSProcessInfo processInfo].lowPowerModeEnabled;
    [nc addObserver:self selector:@selector(handleLowPowerModeChanged)
               name:NSProcessInfoPowerStateDidChangeNotification object:nil];

    [nc addObserver:self selector:@selector(handleAudioRouteChanged:)
               name:AVAudioSessionRouteChangeNotification object:nil];

    [nc addObserver:self selector:@selector(handleScreenCaptureChanged)
               name:UIScreenCapturedDidChangeNotification object:nil];

    [nc addObserver:self selector:@selector(handleVolumeChanged:)
               name:@"AVSystemController_SystemVolumeDidChangeNotification" object:nil];

    [nc addObserver:self selector:@selector(handleOrientationChanged)
               name:UIApplicationDidChangeStatusBarOrientationNotification object:nil];

    [nc addObserver:self selector:@selector(handleScreenshot)
               name:UIApplicationUserDidTakeScreenshotNotification object:nil];

    [self checkOrientation];
}

- (void)refreshSystemStates {
    self.screenRecording = [UIScreen mainScreen].isCaptured;
    self.flashlightOn = [self currentFlashlightLevel] > 0;
    [self.pillView updateIndicatorsWithFlashlightOn:self.flashlightOn recording:self.screenRecording];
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

    if (self.isPlaying && !self.isLocked && self.mediaDuration > 0.5) {
        NSTimeInterval elapsed = [self currentEstimatedElapsed];
        [self.pillView updateProgressElapsed:elapsed duration:self.mediaDuration];
    }
}

- (void)updateClock {
    NSString *now = [self.clockFormatter stringFromDate:[NSDate date]];
    [self.pillView updateClockText:now];
}

#pragma mark - Preferences

- (void)reloadPreferences {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[KZIslandPrefs sharedPrefs] reload];
        self.isTempDismissed = NO;
        [self.pillView applyPreferencesAnimated:YES];
        [self refreshMediaInfo];
        [self updatePresentationAnimated:YES];
    });
}

#pragma mark - Target Mode & Layout

- (KZIslandMode)resolvedTargetMode {
    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];

    if (self.showingTransient) {
        return self.transientMode;
    }
    if (self.isExpanded && p.nowPlayingEnabled && self.hasMedia) {
        return KZIslandModeExpandedMusic;
    }
    if (p.callIndicatorEnabled && self.hasActiveCall) {
        return KZIslandModeActiveCall;
    }
    if (p.nowPlayingEnabled && self.hasMedia && self.isPlaying) {
        return KZIslandModeCompactMusic;
    }
    return KZIslandModeIdle;
}

- (void)updatePresentationAnimated:(BOOL)animated {
    if (!self.window || !self.pillView) return;

    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];
    BOOL shouldHideWindow = !p.enabled
                            || (self.isLocked && !p.showOnLockScreen)
                            || (self.isLandscape && p.hideInLandscape);

    if (shouldHideWindow) {
        self.isExpanded = NO;
        self.dismissBackdrop.hidden = YES;
        self.window.interactiveView = self.pillView;
        self.window.hidden = YES;
        return;
    }

    self.window.hidden = NO;
    CGRect bounds = self.rootVC.view.bounds;
    if (CGRectGetWidth(bounds) < 10.0) {
        bounds = [UIScreen mainScreen].bounds;
    }

    KZIslandMode mode = [self resolvedTargetMode];
    CGSize size = [self.pillView desiredSizeForMode:mode containerWidth:CGRectGetWidth(bounds)];

    CGFloat x = (CGRectGetWidth(bounds) - size.width) * 0.5 + p.offsetX;
    CGFloat minX = 6.0;
    CGFloat maxX = CGRectGetWidth(bounds) - size.width - 6.0;
    x = MAX(minX, MIN(maxX, x));

    CGFloat y = p.offsetY;
    CGRect targetFrame = CGRectMake(x, y, size.width, size.height);

    BOOL hideIdle = (mode == KZIslandModeIdle && (p.idleStyle == KZIslandIdleStyleAutoHide || self.isTempDismissed));
    CGFloat targetAlpha = hideIdle ? 0.0 : 1.0;

    // Manage touch capture backdrop
    if (mode == KZIslandModeExpandedMusic) {
        self.dismissBackdrop.hidden = NO;
        self.window.interactiveView = self.rootVC.view;
    } else {
        self.dismissBackdrop.hidden = YES;
        self.window.interactiveView = self.pillView;
    }

    [self.pillView transitionToMode:mode animated:animated];

    if (animated) {
        [UIView animateWithDuration:0.46
                              delay:0.0
             usingSpringWithDamping:0.78
              initialSpringVelocity:0.65
                            options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                         animations:^{
            self.pillView.frame = targetFrame;
            self.pillView.alpha = targetAlpha;
            [self.pillView layoutIfNeeded];
        } completion:nil];
    } else {
        self.pillView.frame = targetFrame;
        self.pillView.alpha = targetAlpha;
        [self.pillView layoutIfNeeded];
    }
}

#pragma mark - Transient Notices

- (void)showTransientMode:(KZIslandMode)mode duration:(NSTimeInterval)duration {
    if (![KZIslandPrefs sharedPrefs].enabled) return;
    if (self.isLocked && ![KZIslandPrefs sharedPrefs].showOnLockScreen) return;
    if (self.isLandscape && [KZIslandPrefs sharedPrefs].hideInLandscape) return;

    self.isTempDismissed = NO;
    self.isExpanded = NO;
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

#pragma mark - MediaRemote Integration

- (void)handleMediaInfoDidChange {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self refreshMediaInfo];
    });
}

- (void)refreshMediaInfo {
    KZLoadMediaRemote();
    if (!fn_MRGetInfo) {
        [self refreshMediaFallbackFromSB];
        return;
    }

    __weak typeof(self) weakSelf = self;
    fn_MRGetInfo(dispatch_get_main_queue(), ^(CFDictionaryRef infoRef) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;

        NSDictionary *info = (__bridge NSDictionary *)infoRef;
        if (!info || info.count == 0) {
            self.hasMedia = NO;
            self.isPlaying = NO;
            self.mediaTitle = nil;
            self.mediaArtist = nil;
            self.mediaArtwork = nil;
            self.isExpanded = NO;
            [self updatePresentationAnimated:YES];
            return;
        }

        NSString *title = info[@"kMRMediaRemoteNowPlayingInfoTitle"];
        NSString *artist = info[@"kMRMediaRemoteNowPlayingInfoArtist"];
        NSData *artData = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
        NSNumber *durationNum = info[@"kMRMediaRemoteNowPlayingInfoDuration"];
        NSNumber *elapsedNum = info[@"kMRMediaRemoteNowPlayingInfoElapsedTime"];
        NSDate *timestamp = info[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
        NSNumber *rateNum = info[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"];

        self.mediaTitle = title;
        self.mediaArtist = artist;
        self.mediaDuration = durationNum ? durationNum.doubleValue : 0.0;
        self.mediaBaseElapsed = elapsedNum ? elapsedNum.doubleValue : 0.0;
        self.mediaTimestamp = timestamp ?: [NSDate date];
        self.hasMedia = (title.length > 0 || artist.length > 0 || artData != nil);

        if (artData && artData.length > 0) {
            UIImage *img = [UIImage imageWithData:artData];
            if (img) self.mediaArtwork = img;
        } else {
            self.mediaArtwork = nil;
        }

        if (rateNum) {
            self.isPlaying = (rateNum.doubleValue > 0.01);
        }

        if (fn_MRGetPlaying) {
            fn_MRGetPlaying(dispatch_get_main_queue(), ^(Boolean playing) {
                self.isPlaying = (BOOL)playing;
                [self applyMediaToPill];
            });
        } else {
            [self applyMediaToPill];
        }
    });
}

- (void)refreshMediaFallbackFromSB {
    Class cls = NSClassFromString(@"SBMediaController");
    if (!cls) return;
    id mc = [cls sharedInstance];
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
    if (self.mediaDuration > 0.5) {
        return MIN(self.mediaDuration, MAX(0.0, base));
    }
    return MAX(0.0, base);
}

- (void)applyMediaToPill {
    if (self.isPlaying) {
        self.isTempDismissed = NO;
    }
    [self.pillView updateMediaTitle:self.mediaTitle
                             artist:self.mediaArtist
                            artwork:self.mediaArtwork
                          isPlaying:self.isPlaying
                            elapsed:[self currentEstimatedElapsed]
                           duration:self.mediaDuration];
    if (!self.showingTransient) {
        [self updatePresentationAnimated:YES];
    }
}

#pragma mark - System Event Handlers

- (void)handleBatteryStateChanged {
    if (![KZIslandPrefs sharedPrefs].chargingNoticeEnabled) return;
    UIDevice *dev = [UIDevice currentDevice];
    UIDeviceBatteryState state = dev.batteryState;
    if (state == self.lastBatteryState) return;
    self.lastBatteryState = state;

    int pct = (int)llroundf(MAX(0.0f, dev.batteryLevel) * 100.0f);
    NSString *pctText = (dev.batteryLevel >= 0) ? [NSString stringWithFormat:@"%d%%", pct] : @"";

    if (state == UIDeviceBatteryStateCharging) {
        [self triggerHapticLight];
        [self showNoticeSymbol:@"bolt.fill" color:[UIColor systemGreenColor] title:@"Đang sạc" subtitle:pctText];
    } else if (state == UIDeviceBatteryStateFull) {
        [self showNoticeSymbol:@"battery.100" color:[UIColor systemGreenColor] title:@"Pin đã đầy" subtitle:@"100%"];
    }
}

- (void)handleLowPowerModeChanged {
    BOOL enabled = [NSProcessInfo processInfo].lowPowerModeEnabled;
    if (enabled == self.lastLowPowerMode) return;
    self.lastLowPowerMode = enabled;
    if (![KZIslandPrefs sharedPrefs].lowPowerNoticeEnabled) return;

    if (enabled) {
        [self showNoticeSymbol:@"battery.25" color:[UIColor systemYellowColor] title:@"Nguồn điện thấp" subtitle:@"Bật"];
    } else {
        [self showNoticeSymbol:@"battery.75" color:[UIColor systemGreenColor] title:@"Nguồn điện thấp" subtitle:@"Tắt"];
    }
}

- (void)handleRingerMuted:(BOOL)muted {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![KZIslandPrefs sharedPrefs].ringerNoticeEnabled) return;
        [self triggerHapticLight];
        if (muted) {
            [self showNoticeSymbol:@"bell.slash.fill" color:[UIColor systemRedColor] title:@"Im lặng" subtitle:@"Bật"];
        } else {
            [self showNoticeSymbol:@"bell.fill" color:[UIColor whiteColor] title:@"Chuông" subtitle:@"Bật"];
        }
    });
}

- (void)handleAirplaneModeChanged:(BOOL)enabled {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![KZIslandPrefs sharedPrefs].airplaneNoticeEnabled) return;
        if (enabled) {
            [self showNoticeSymbol:@"airplane" color:[UIColor systemOrangeColor] title:@"Chế độ máy bay" subtitle:@"Bật"];
        } else {
            [self showNoticeSymbol:@"airplane" color:[UIColor colorWithWhite:0.8 alpha:1.0] title:@"Chế độ máy bay" subtitle:@"Tắt"];
        }
    });
}

- (void)handleFlashlightLevelChanged:(NSUInteger)level {
    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL on = (level > 0);
        if (on == self.flashlightOn) return;
        self.flashlightOn = on;
        [self.pillView updateIndicatorsWithFlashlightOn:on recording:self.screenRecording];
        if (![KZIslandPrefs sharedPrefs].flashlightNoticeEnabled) return;

        if (on) {
            [self showNoticeSymbol:@"flashlight.on.fill" color:[UIColor colorWithRed:1.0 green:0.85 blue:0.35 alpha:1.0] title:@"Đèn pin" subtitle:@"Bật"];
        } else {
            [self showNoticeSymbol:@"flashlight.off.fill" color:[UIColor colorWithWhite:0.78 alpha:1.0] title:@"Đèn pin" subtitle:@"Tắt"];
        }
    });
}

- (void)handleAudioRouteChanged:(NSNotification *)note {
    if (![KZIslandPrefs sharedPrefs].audioRouteNoticeEnabled) return;
    NSNumber *reasonNum = note.userInfo[AVAudioSessionRouteChangeReasonKey];
    if (!reasonNum) return;
    AVAudioSessionRouteChangeReason reason = (AVAudioSessionRouteChangeReason)reasonNum.unsignedIntegerValue;
    if (reason != AVAudioSessionRouteChangeReasonNewDeviceAvailable) return;

    dispatch_async(dispatch_get_main_queue(), ^{
        AVAudioSessionPortDescription *outPort = [AVAudioSession sharedInstance].currentRoute.outputs.firstObject;
        NSString *name = outPort.portName ?: @"Thiết bị âm thanh";
        NSString *sym = @"headphones";
        if ([outPort.portType isEqualToString:AVAudioSessionPortBluetoothA2DP] ||
            [outPort.portType isEqualToString:AVAudioSessionPortBluetoothHFP] ||
            [outPort.portType isEqualToString:AVAudioSessionPortBluetoothLE]) {
            sym = [name.lowercaseString containsString:@"airpod"] ? @"airpodspro" : @"beats.headphones";
        }
        [self showNoticeSymbol:sym color:[UIColor systemCyanColor] title:name subtitle:@"Đã kết nối"];
    });
}

- (void)handleScreenCaptureChanged {
    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL rec = [UIScreen mainScreen].isCaptured;
        self.screenRecording = rec;
        [self.pillView updateIndicatorsWithFlashlightOn:self.flashlightOn recording:rec];
        if (![KZIslandPrefs sharedPrefs].screenRecordingIndicatorEnabled) return;
        if (rec) {
            [self showNoticeSymbol:@"record.circle.fill" color:[UIColor systemRedColor] title:@"Ghi màn hình" subtitle:@"Đang bật"];
        }
    });
}

- (void)handleVolumeChanged:(NSNotification *)note {
    NSDictionary *ui = note.userInfo;
    if (!ui) return;

    NSString *category = ui[@"AVSystemController_AudioCategoryNotificationParameter"];
    if (category && ![category isEqualToString:@"Audio/Video"] && ![category isEqualToString:@"Ringtone"]) {
        return;
    }

    NSString *reason = ui[@"AVSystemController_AudioVolumeChangeReasonNotificationParameter"];
    if (reason && [reason isEqualToString:@"RouteChange"]) {
        return;
    }

    NSNumber *volNum = ui[@"AVSystemController_AudioVolumeNotificationParameter"];
    if (!volNum) return;
    float vol = volNum.floatValue;

    if (self.hasRecordedVolume && fabsf(vol - self.lastVolume) < 0.002f) {
        return;
    }
    self.hasRecordedVolume = YES;
    self.lastVolume = vol;

    if (![KZIslandPrefs sharedPrefs].volumeHUDEnabled) return;

    dispatch_async(dispatch_get_main_queue(), ^{
        [self.pillView configureVolume:vol muted:(vol <= 0.001f)];
        [self showTransientMode:KZIslandModeVolumeHUD duration:1.8];
    });
}

- (void)handleLockStateChanged:(BOOL)locked {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.isLocked = locked;
        if (locked) {
            self.isExpanded = NO;
        }
        [self updatePresentationAnimated:NO];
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
    if (scene) {
        self.isLandscape = UIInterfaceOrientationIsLandscape(scene.interfaceOrientation);
    } else {
        CGRect bounds = [UIScreen mainScreen].bounds;
        self.isLandscape = CGRectGetWidth(bounds) > CGRectGetHeight(bounds);
    }
}

- (void)handleScreenshot {
    if (![KZIslandPrefs sharedPrefs].hideInScreenshots) return;
    // Brief subtle feedback reset after screenshot
    dispatch_async(dispatch_get_main_queue(), ^{
        self.pillView.alpha = 0.0;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self updatePresentationAnimated:YES];
        });
    });
}

- (void)handleNotificationWithAppID:(NSString *)bundleID
                              title:(NSString *)title
                               body:(NSString *)body
                               icon:(UIImage *)icon {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![KZIslandPrefs sharedPrefs].notificationPeekEnabled) return;
        if (!title.length && !body.length) return;

        self.lastNotifBundleID = bundleID;
        UIImage *resolvedIcon = icon;
        if (!resolvedIcon && bundleID.length > 0 && [UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) {
            resolvedIcon = [UIImage _applicationIconImageForBundleIdentifier:bundleID format:0 scale:[UIScreen mainScreen].scale];
        }

        [self.pillView configureNotificationWithAppIcon:resolvedIcon title:title body:body];
        [self showTransientMode:KZIslandModeNotificationPeek duration:[KZIslandPrefs sharedPrefs].noticeDuration + 0.8];
    });
}

- (void)checkActiveCall {
    if (![KZIslandPrefs sharedPrefs].callIndicatorEnabled) {
        if (self.hasActiveCall) {
            self.hasActiveCall = NO;
            [self updatePresentationAnimated:YES];
        }
        return;
    }

    Class tcCls = NSClassFromString(@"TUCallCenter");
    if (!tcCls || ![tcCls respondsToSelector:@selector(sharedInstance)]) return;
    id center = [tcCls sharedInstance];
    if (!center || ![center respondsToSelector:@selector(frontmostCall)]) return;

    TUCall *call = [center frontmostCall];
    if (!call) {
        if (self.hasActiveCall) {
            self.hasActiveCall = NO;
            [self updatePresentationAnimated:YES];
        }
        return;
    }

    NSString *name = ([call respondsToSelector:@selector(displayName)] ? call.displayName : nil)
                     ?: ([call respondsToSelector:@selector(displayFirstName)] ? call.displayFirstName : nil)
                     ?: @"Cuộc gọi";
    NSTimeInterval dur = [call respondsToSelector:@selector(callDuration)] ? call.callDuration : 0;
    BOOL changed = !self.hasActiveCall;
    self.hasActiveCall = YES;
    self.activeCallName = name;
    self.activeCallDuration = dur;

    [self.pillView configureActiveCallWithName:name durationText:KZFormatCallTime(dur)];
    if (changed) {
        [self updatePresentationAnimated:YES];
    }
}

- (BOOL)shouldSuppressStockVolumeHUD {
    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];
    return p.enabled && p.volumeHUDEnabled && p.hideStockVolumeHUD;
}

#pragma mark - Actions & Gestures

- (void)toggleExpanded {
    if (!self.hasMedia) return;
    self.showingTransient = NO;
    self.isExpanded = !self.isExpanded;
    [self triggerHapticLight];
    [self updatePresentationAnimated:YES];
}

- (void)performGestureAction:(KZIslandGestureAction)action {
    switch (action) {
        case KZIslandGestureActionNone:
            break;
        case KZIslandGestureActionExpandCollapse:
            if (self.showingTransient) {
                [self dismissTransient];
            } else if (self.hasMedia && [KZIslandPrefs sharedPrefs].nowPlayingEnabled) {
                [self toggleExpanded];
            } else if (self.hasActiveCall) {
                [self launchApp:@"com.apple.mobilephone"];
            }
            break;
        case KZIslandGestureActionOpenApp:
            if (self.lastNotifBundleID.length > 0 && self.showingTransient && self.transientMode == KZIslandModeNotificationPeek) {
                [self launchApp:self.lastNotifBundleID];
                [self dismissTransient];
            } else {
                [self openNowPlayingApp];
            }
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
    }
}

- (void)handleSingleTap {
    if (self.showingTransient) {
        if (self.transientMode == KZIslandModeNotificationPeek && self.lastNotifBundleID.length > 0) {
            [self triggerHapticLight];
            [self launchApp:self.lastNotifBundleID];
        }
        [self dismissTransient];
        return;
    }
    if (self.isExpanded) {
        return;
    }
    [self performGestureAction:[KZIslandPrefs sharedPrefs].singleTapAction];
}

- (void)handleDoubleTap {
    [self triggerHapticLight];
    [self performGestureAction:[KZIslandPrefs sharedPrefs].doubleTapAction];
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateBegan) return;
    [self triggerHapticMedium];
    [self performGestureAction:[KZIslandPrefs sharedPrefs].longPressAction];
}

- (void)handleSwipeLeft {
    if (![KZIslandPrefs sharedPrefs].swipeTracksEnabled || !self.hasMedia) return;
    [self islandPillDidTapNext];
}

- (void)handleSwipeRight {
    if (![KZIslandPrefs sharedPrefs].swipeTracksEnabled || !self.hasMedia) return;
    [self islandPillDidTapPrevious];
}

- (void)handleSwipeUp {
    if (![KZIslandPrefs sharedPrefs].swipeUpDismissEnabled) return;
    [self triggerHapticLight];
    if (self.showingTransient) {
        [self dismissTransient];
    } else if (self.isExpanded) {
        self.isExpanded = NO;
        [self updatePresentationAnimated:YES];
    } else if ([KZIslandPrefs sharedPrefs].idleStyle == KZIslandIdleStyleAutoHide) {
        self.isTempDismissed = YES;
        [self updatePresentationAnimated:YES];
    }
}

- (void)handleBackdropTap {
    if (self.isExpanded) {
        self.isExpanded = NO;
        [self updatePresentationAnimated:YES];
    }
}

#pragma mark - Helpers

- (NSUInteger)currentFlashlightLevel {
    Class cls = NSClassFromString(@"SBUIFlashlightController");
    if (!cls || ![cls respondsToSelector:@selector(sharedInstance)]) return 0;
    SBUIFlashlightController *ctrl = (SBUIFlashlightController *)[cls sharedInstance];
    if (!ctrl || ![ctrl respondsToSelector:@selector(level)]) return 0;
    return [ctrl level];
}

- (void)toggleFlashlight {
    Class cls = NSClassFromString(@"SBUIFlashlightController");
    if (!cls || ![cls respondsToSelector:@selector(sharedInstance)]) return;
    SBUIFlashlightController *ctrl = (SBUIFlashlightController *)[cls sharedInstance];
    if (!ctrl) return;

    NSUInteger cur = [ctrl respondsToSelector:@selector(level)] ? [ctrl level] : 0;
    if (cur > 0) {
        if ([ctrl respondsToSelector:@selector(turnFlashlightOffForReason:)]) {
            [ctrl turnFlashlightOffForReason:@"KZIsland"];
        } else if ([ctrl respondsToSelector:@selector(setLevel:withReason:)]) {
            [ctrl setLevel:0 withReason:@"KZIsland"];
        }
    } else {
        if ([ctrl respondsToSelector:@selector(turnFlashlightOnForReason:)]) {
            [ctrl turnFlashlightOnForReason:@"KZIsland"];
        } else if ([ctrl respondsToSelector:@selector(setLevel:withReason:)]) {
            [ctrl setLevel:2 withReason:@"KZIsland"];
        }
    }
}

- (void)openNowPlayingApp {
    Class cls = NSClassFromString(@"SBMediaController");
    if (!cls) return;
    id mc = [cls sharedInstance];
    if (!mc || ![mc respondsToSelector:@selector(nowPlayingApplication)]) return;
    SBApplication *app = [mc nowPlayingApplication];
    if (app && app.bundleIdentifier.length > 0) {
        [self launchApp:app.bundleIdentifier];
    }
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
    Class cls = NSClassFromString(@"SBMediaController");
    if (!cls) return;
    id mc = [cls sharedInstance];
    if ([mc respondsToSelector:@selector(togglePlayPauseForEventSource:)]) {
        [mc togglePlayPauseForEventSource:0];
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self refreshMediaInfo];
    });
}

- (void)islandPillDidTapNext {
    [self triggerHapticLight];
    Class cls = NSClassFromString(@"SBMediaController");
    if (!cls) return;
    id mc = [cls sharedInstance];
    if ([mc respondsToSelector:@selector(changeTrack:eventSource:)]) {
        [mc changeTrack:1 eventSource:0];
    }
}

- (void)islandPillDidTapPrevious {
    [self triggerHapticLight];
    Class cls = NSClassFromString(@"SBMediaController");
    if (!cls) return;
    id mc = [cls sharedInstance];
    if ([mc respondsToSelector:@selector(changeTrack:eventSource:)]) {
        [mc changeTrack:-1 eventSource:0];
    }
}

- (void)islandPillDidTapArtwork {
    [self triggerHapticLight];
    [self openNowPlayingApp];
    self.isExpanded = NO;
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

@end
