#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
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

#pragma mark - SpringBoard Lifecycle

%hook SpringBoard

- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[KZIslandController sharedInstance] startIfNeeded];
    });
}

%end

#pragma mark - Lock / Unlock & Touch ID

%hook SBLockScreenManager

- (void)_setUILocked:(BOOL)locked {
    %orig;
    [[KZIslandController sharedInstance] handleLockStateChanged:locked];
}

%end

#pragma mark - Now Playing Backup Hook

%hook SBMediaController

- (void)setNowPlayingInfo:(id)info {
    %orig;
    [[KZIslandController sharedInstance] handleMediaInfoDidChange];
}

%end

#pragma mark - Ringer / Mute Switch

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

#pragma mark - Lightweight Notification Peek

%hook NCNotificationDispatcher

- (void)postNotificationWithRequest:(NCNotificationRequest *)request {
    %orig;
    if (!request || ![request respondsToSelector:@selector(content)]) return;
    NCNotificationContent *content = request.content;
    if (!content) return;

    NSString *bundleID = [request respondsToSelector:@selector(sectionIdentifier)] ? request.sectionIdentifier : nil;
    NSString *title = ([content respondsToSelector:@selector(title)] ? content.title : nil)
                      ?: ([content respondsToSelector:@selector(header)] ? content.header : nil);
    NSString *body = [content respondsToSelector:@selector(message)] ? content.message : nil;
    UIImage *icon = [content respondsToSelector:@selector(icon)] ? content.icon : nil;

    [[KZIslandController sharedInstance] handleNotificationWithAppID:bundleID
                                                               title:title
                                                                body:body
                                                                icon:icon];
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
}
