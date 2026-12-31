#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/message.h>
#import "KZIslandHeaders.h"
#import "KZIslandPrefs.h"
#import "KZIslandController.h"

static void KZPrefsChangedCallback(CFNotificationCenterRef center,
                                   void *observer,
                                   CFStringRef name,
                                   const void *object,
                                   CFDictionaryRef userInfo) {
    [[KZIslandController sharedInstance] reloadPreferences];
}

static void KZToggleExpandCallback(CFNotificationCenterRef center,
                                   void *observer,
                                   CFStringRef name,
                                   const void *object,
                                   CFDictionaryRef userInfo) {
    [[KZIslandController sharedInstance] toggleExpanded];
}

static void KZRespringCallback(CFNotificationCenterRef center,
                               void *observer,
                               CFStringRef name,
                               const void *object,
                               CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        Class fbClass = NSClassFromString(@"FBSystemService");
        if (fbClass && [fbClass respondsToSelector:@selector(sharedInstance)]) {
            id service = [fbClass performSelector:@selector(sharedInstance)];
            if (service && [service respondsToSelector:@selector(exitAndRelaunch:)]) {
                void (*relaunchFn)(id, SEL, BOOL) = (void (*)(id, SEL, BOOL))objc_msgSend;
                relaunchFn(service, @selector(exitAndRelaunch:), YES);
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                    exit(0);
                });
                return;
            }
        }
        exit(0);
    });
}

#pragma mark - SpringBoard Lifecycle

%hook SpringBoard

- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[KZIslandController sharedInstance] startIfNeeded];
    });
}

%end

#pragma mark - Real Authentication & Lock State (No false Touch ID on NC swipe!)

%hook SBLockScreenManager

- (void)_setUILocked:(BOOL)locked {
    %orig;
    [[KZIslandController sharedInstance] handleLockStateChanged:locked];
}

%end

%hook SBFUserAuthenticationController

- (void)_setAuthState:(long long)state {
    %orig;
    BOOL authed = NO;
    if ([self respondsToSelector:@selector(isAuthenticated)]) {
        authed = [self isAuthenticated];
    } else {
        authed = (state == 1 || state == 2);
    }
    [[KZIslandController sharedInstance] handleAuthStateChanged:authed];
}

%end

#pragma mark - Now Playing Backup Hook

%hook SBMediaController

- (void)setNowPlayingInfo:(id)info {
    %orig;
    if ([info isKindOfClass:[NSDictionary class]]) {
        [[KZIslandController sharedInstance] handleDirectNowPlayingInfo:(NSDictionary *)info];
    } else {
        [[KZIslandController sharedInstance] handleMediaInfoDidChange];
    }
}

%end

#pragma mark - Safe Third-Party Artwork Capture (iOS 15 MediaControlsUI)

%hook MRUArtworkView

- (void)setArtworkImage:(UIImage *)image {
    %orig;
    if (image && [image isKindOfClass:[UIImage class]]) {
        [[KZIslandController sharedInstance] handleCapturedArtwork:image];
    }
}

%end

#pragma mark - Suppress Stock Incoming Call Banner (Show on Dynamic Island!)

%hook SBInCallBannerPresentableViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    if ([[KZIslandController sharedInstance] shouldSuppressStockCallBanner]) {
        self.view.hidden = YES;
        self.view.alpha = 0.0;
    }
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if ([[KZIslandController sharedInstance] shouldSuppressStockCallBanner]) {
        self.view.hidden = YES;
        self.view.alpha = 0.0;
    }
}

%end

#pragma mark - Auto-Hide Dynamic Island During App Notification Banners

%hook SBBannerManager

- (void)presenter:(id)presenter willPresentPresentable:(id)presentable withTransitionCoordinator:(id)coordinator userInfo:(id)userInfo {
    %orig;
    [[KZIslandController sharedInstance] handleNotificationBannerWillPresent:presentable manager:self];
}

- (void)presenter:(id)presenter willDismissPresentable:(id)presentable withTransitionCoordinator:(id)coordinator userInfo:(id)userInfo {
    %orig;
    if (coordinator && [coordinator respondsToSelector:@selector(animateAlongsideTransition:completion:)]) {
        [coordinator animateAlongsideTransition:nil completion:^(id context) {
            [[KZIslandController sharedInstance] handleNotificationBannerWillDismiss:presentable manager:self];
        }];
    } else {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.22 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [[KZIslandController sharedInstance] handleNotificationBannerWillDismiss:presentable manager:self];
        });
    }
}

- (void)presenterRelinquishesVisibility:(id)presenter {
    %orig;
    [[KZIslandController sharedInstance] handleAllNotificationBannersDismissed:self];
}

%end

#pragma mark - Ringer / Mute Switch (Suppress Stock HUD, Keep Dynamic Island)

%hook SBRingerControl

- (void)setRingerMuted:(BOOL)muted {
    BOOL prev = NO;
    if ([self respondsToSelector:@selector(isRingerMuted)]) {
        prev = [self isRingerMuted];
    }
    %orig;
    if (prev != muted) {
        [[KZIslandController sharedInstance] handleRingerMuted:muted];
    }
}

- (void)setRingerMuted:(BOOL)muted withFeedback:(BOOL)feedback reason:(id)reason clientType:(unsigned int)clientType {
    BOOL prev = NO;
    if ([self respondsToSelector:@selector(isRingerMuted)]) {
        prev = [self isRingerMuted];
    }
    %orig;
    if (prev != muted) {
        [[KZIslandController sharedInstance] handleRingerMuted:muted];
    }
}

- (void)activateRingerHUD:(int)arg1 withInitialVolume:(float)arg2 fromSource:(unsigned long long)arg3 {
    if ([[KZIslandController sharedInstance] shouldSuppressStockRingerHUD]) {
        BOOL muted = [self respondsToSelector:@selector(isRingerMuted)] ? [self isRingerMuted] : (arg1 == 0);
        [[KZIslandController sharedInstance] handleRingerMuted:muted];
        return;
    }
    %orig;
}

- (void)activateRingerHUDForVolume:(float)arg1 withReason:(id)arg2 {
    if ([[KZIslandController sharedInstance] shouldSuppressStockRingerHUD]) {
        BOOL muted = [self respondsToSelector:@selector(isRingerMuted)] ? [self isRingerMuted] : NO;
        [[KZIslandController sharedInstance] handleRingerMuted:muted];
        return;
    }
    %orig;
}

%end

%hook SBRingerHUDViewController

- (void)presentForMuteSwitch:(BOOL)mute {
    if ([[KZIslandController sharedInstance] shouldSuppressStockRingerHUD]) {
        [[KZIslandController sharedInstance] handleRingerMuted:mute];
        return;
    }
    %orig;
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    if ([[KZIslandController sharedInstance] shouldSuppressStockRingerHUD]) {
        self.view.hidden = YES;
        self.view.alpha = 0.0;
    } else {
        self.view.hidden = NO;
        self.view.alpha = 1.0;
    }
}

%end

%hook SBRingerPillView

- (void)didMoveToWindow {
    %orig;
    if ([[KZIslandController sharedInstance] shouldSuppressStockRingerHUD]) {
        self.hidden = YES;
        self.alpha = 0.0;
    }
}

- (void)layoutSubviews {
    %orig;
    if ([[KZIslandController sharedInstance] shouldSuppressStockRingerHUD]) {
        self.hidden = YES;
        self.alpha = 0.0;
    }
}

%end

#pragma mark - Airplane Mode

%hook SBAirplaneModeController

- (void)setInAirplaneMode:(BOOL)enabled {
    %orig;
    [[KZIslandController sharedInstance] handleAirplaneModeChanged:enabled];
}

%end

#pragma mark - Flashlight

%hook SBUIFlashlightController

- (void)setLevel:(NSUInteger)level withReason:(NSString *)reason {
    %orig;
    [[KZIslandController sharedInstance] handleFlashlightLevelChanged:level];
}

- (void)_postLevelChangeNotification:(NSUInteger)level {
    %orig;
    [[KZIslandController sharedInstance] handleFlashlightLevelChanged:level];
}

%end

#pragma mark - Guaranteed Volume HUD Hooks (iOS 15.8.8)

%hook SBVolumeControl

- (void)increaseVolume {
    %orig;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.03 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[KZIslandController sharedInstance] handleHardwareVolumeButtonDelta];
    });
}

- (void)decreaseVolume {
    %orig;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.03 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[KZIslandController sharedInstance] handleHardwareVolumeButtonDelta];
    });
}

- (void)setActiveCategoryVolume:(float)volume {
    %orig;
    [[KZIslandController sharedInstance] handleHardwareVolume:volume];
}

- (void)_presentVolumeHUDWithVolume:(float)volume mode:(int)mode {
    [[KZIslandController sharedInstance] handleHardwareVolume:volume];
    if (![[KZIslandController sharedInstance] shouldSuppressStockVolumeHUD]) {
        %orig;
    }
}

- (void)_presentVolumeHUDWithVolume:(float)volume forCategory:(id)category {
    [[KZIslandController sharedInstance] handleHardwareVolume:volume];
    if (![[KZIslandController sharedInstance] shouldSuppressStockVolumeHUD]) {
        %orig;
    }
}

- (void)presentVolumeHUDWithVolume:(float)volume forCategory:(id)category {
    [[KZIslandController sharedInstance] handleHardwareVolume:volume];
    if (![[KZIslandController sharedInstance] shouldSuppressStockVolumeHUD]) {
        %orig;
    }
}

%end

%hook SBVolumeHUDCoordinator

- (void)_presentVolumeHUDWithVolume:(float)volume forCategory:(id)category {
    [[KZIslandController sharedInstance] handleHardwareVolume:volume];
    if (![[KZIslandController sharedInstance] shouldSuppressStockVolumeHUD]) {
        %orig;
    }
}

- (void)presentVolumeHUDWithVolume:(float)volume forCategory:(id)category {
    [[KZIslandController sharedInstance] handleHardwareVolume:volume];
    if (![[KZIslandController sharedInstance] shouldSuppressStockVolumeHUD]) {
        %orig;
    }
}

%end

%hook SBVolumeHUDViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    if ([[KZIslandController sharedInstance] shouldSuppressStockVolumeHUD]) {
        self.view.hidden = YES;
        self.view.alpha = 0.0;
    } else {
        self.view.hidden = NO;
        self.view.alpha = 1.0;
    }
}

%end

%hook SBElasticVolumeViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    if ([[KZIslandController sharedInstance] shouldSuppressStockVolumeHUD]) {
        self.view.hidden = YES;
        self.view.alpha = 0.0;
    } else {
        self.view.hidden = NO;
        self.view.alpha = 1.0;
    }
}

%end

#pragma mark - Constructor

%ctor {
    CFNotificationCenterRef darwin = CFNotificationCenterGetDarwinNotifyCenter();
    CFNotificationCenterAddObserver(darwin, NULL, KZPrefsChangedCallback,
                                    (__bridge CFStringRef)kKZIslandPrefsChangedNotification,
                                    NULL, CFNotificationSuspensionBehaviorCoalesce);
    CFNotificationCenterAddObserver(darwin, NULL, KZToggleExpandCallback,
                                    (__bridge CFStringRef)kKZIslandToggleExpandNotification,
                                    NULL, CFNotificationSuspensionBehaviorCoalesce);
    CFNotificationCenterAddObserver(darwin, NULL, KZRespringCallback,
                                    (__bridge CFStringRef)kKZIslandRespringNotification,
                                    NULL, CFNotificationSuspensionBehaviorCoalesce);
}
