#import "KZIslandPrefs.h"
#import <CoreFoundation/CoreFoundation.h>

NSString *const kKZIslandPrefsDomain = @"com.kz.kzisland";
NSString *const kKZIslandPrefsChangedNotification = @"com.kz.kzisland/ReloadPrefs";
NSString *const kKZIslandToggleExpandNotification = @"com.kz.kzisland/ToggleExpand";
NSString *const kKZIslandRespringNotification = @"com.kz.kzisland/Respring";

@interface KZIslandPrefs ()
@property (nonatomic, assign) BOOL enabled;

@property (nonatomic, assign) KZIslandNotchShape notchShape;
@property (nonatomic, assign) KZIslandIdleStyle idleStyle;
@property (nonatomic, assign) KZIslandCameraColor cameraDotColor;
@property (nonatomic, assign) BOOL mergeCameraWithClock;
@property (nonatomic, assign) BOOL alwaysShowClock;
@property (nonatomic, assign) BOOL albumTintEnabled;
@property (nonatomic, assign) CGFloat globalScale;
@property (nonatomic, assign) CGFloat pillWidth;
@property (nonatomic, assign) CGFloat pillHeight;
@property (nonatomic, assign) CGFloat offsetY;
@property (nonatomic, assign) CGFloat offsetX;
@property (nonatomic, assign) CGFloat cornerRadius;
@property (nonatomic, assign) CGFloat backgroundAlpha;
@property (nonatomic, assign) BOOL hideInLandscape;
@property (nonatomic, assign) BOOL showOnLockScreen;
@property (nonatomic, assign) BOOL hideInScreenshots;
@property (nonatomic, assign) BOOL showSubtleBorder;
@property (nonatomic, assign) BOOL splitBubbleEnabled;

@property (nonatomic, assign) BOOL nowPlayingEnabled;
@property (nonatomic, assign) BOOL visualizerEnabled;
@property (nonatomic, assign) BOOL volumeHUDEnabled;
@property (nonatomic, assign) BOOL hideStockVolumeHUD;
@property (nonatomic, assign) BOOL brightnessHUDEnabled;
@property (nonatomic, assign) BOOL flashlightBeamCardEnabled;
@property (nonatomic, assign) BOOL flashlightNoticeEnabled;
@property (nonatomic, assign) BOOL chargingNoticeEnabled;
@property (nonatomic, assign) BOOL lowBatteryNoticeEnabled;
@property (nonatomic, assign) BOOL lowPowerNoticeEnabled;
@property (nonatomic, assign) BOOL ringerNoticeEnabled;
@property (nonatomic, assign) BOOL hideStockRingerHUD;
@property (nonatomic, assign) BOOL airplaneNoticeEnabled;
@property (nonatomic, assign) BOOL focusNoticeEnabled;
@property (nonatomic, assign) BOOL audioRouteNoticeEnabled;
@property (nonatomic, assign) BOOL screenRecordingIndicatorEnabled;
@property (nonatomic, assign) BOOL callIndicatorEnabled;
@property (nonatomic, assign) BOOL hideStockCallBanner;
@property (nonatomic, assign) BOOL touchIDNoticeEnabled;
@property (nonatomic, assign) BOOL clipboardNoticeEnabled;
@property (nonatomic, assign) BOOL hideDuringNotifications;
@property (nonatomic, assign) NSTimeInterval noticeDuration;

@property (nonatomic, assign) KZIslandGestureAction singleTapAction;
@property (nonatomic, assign) KZIslandGestureAction doubleTapAction;
@property (nonatomic, assign) KZIslandGestureAction longPressAction;
@property (nonatomic, assign) BOOL swipeTracksEnabled;
@property (nonatomic, assign) BOOL swipeUpDismissEnabled;
@property (nonatomic, assign) BOOL hapticEnabled;
@end

static BOOL KZBoolForKey(NSDictionary *dict, NSString *key, BOOL fallback) {
    id val = dict[key];
    if ([val respondsToSelector:@selector(boolValue)]) return [val boolValue];
    return fallback;
}

static NSInteger KZIntForKey(NSDictionary *dict, NSString *key, NSInteger fallback) {
    id val = dict[key];
    if ([val respondsToSelector:@selector(integerValue)]) return [val integerValue];
    return fallback;
}

static CGFloat KZFloatForKey(NSDictionary *dict, NSString *key, CGFloat fallback) {
    id val = dict[key];
    if ([val respondsToSelector:@selector(doubleValue)]) return (CGFloat)[val doubleValue];
    return fallback;
}

@implementation KZIslandPrefs

+ (instancetype)sharedPrefs {
    static KZIslandPrefs *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[KZIslandPrefs alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        [self reload];
    }
    return self;
}

- (NSDictionary *)loadDictionary {
    CFStringRef domain = (__bridge CFStringRef)kKZIslandPrefsDomain;
    CFPreferencesAppSynchronize(domain);

    CFArrayRef keys = CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (!keys) return @{};

    CFDictionaryRef cfDict = CFPreferencesCopyMultiple(keys, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFRelease(keys);
    if (!cfDict) return @{};

    NSDictionary *result = [(__bridge NSDictionary *)cfDict copy];
    CFRelease(cfDict);
    return result ?: @{};
}

- (void)reload {
    NSDictionary *d = [self loadDictionary];

    self.enabled = KZBoolForKey(d, @"enabled", YES);

    self.notchShape = (KZIslandNotchShape)KZIntForKey(d, @"notchShape", KZIslandShapePill);
    self.idleStyle = (KZIslandIdleStyle)KZIntForKey(d, @"idleStyle", KZIslandIdleStyleMiniClock);
    self.cameraDotColor = (KZIslandCameraColor)KZIntForKey(d, @"cameraDotColor", KZIslandCameraColorAppleNavy);
    self.mergeCameraWithClock = KZBoolForKey(d, @"mergeCameraWithClock", NO);
    self.alwaysShowClock = KZBoolForKey(d, @"alwaysShowClock", YES);
    self.albumTintEnabled = KZBoolForKey(d, @"albumTintEnabled", YES);
    self.globalScale = MAX(0.75, MIN(1.25, KZFloatForKey(d, @"globalScale", 0.94)));
    self.pillWidth = MAX(56.0, MIN(220.0, KZFloatForKey(d, @"pillWidth", 104.0)));
    self.pillHeight = MAX(18.0, MIN(46.0, KZFloatForKey(d, @"pillHeight", 23.0)));
    self.offsetY = MAX(0.0, MIN(56.0, KZFloatForKey(d, @"offsetY", 2.0)));
    self.offsetX = MAX(-80.0, MIN(80.0, KZFloatForKey(d, @"offsetX", 0.0)));
    self.cornerRadius = MAX(6.0, MIN(30.0, KZFloatForKey(d, @"cornerRadius", 11.5)));
    self.backgroundAlpha = MAX(0.45, MIN(1.0, KZFloatForKey(d, @"backgroundAlpha", 0.96)));
    self.hideInLandscape = KZBoolForKey(d, @"hideInLandscape", YES);
    self.showOnLockScreen = KZBoolForKey(d, @"showOnLockScreen", YES);
    self.hideInScreenshots = KZBoolForKey(d, @"hideInScreenshots", NO);
    self.showSubtleBorder = KZBoolForKey(d, @"showSubtleBorder", YES);
    self.splitBubbleEnabled = KZBoolForKey(d, @"splitBubbleEnabled", YES);

    self.nowPlayingEnabled = KZBoolForKey(d, @"nowPlayingEnabled", YES);
    self.visualizerEnabled = KZBoolForKey(d, @"visualizerEnabled", YES);
    self.volumeHUDEnabled = KZBoolForKey(d, @"volumeHUDEnabled", YES);
    self.hideStockVolumeHUD = KZBoolForKey(d, @"hideStockVolumeHUD", YES);
    self.brightnessHUDEnabled = KZBoolForKey(d, @"brightnessHUDEnabled", YES);
    self.flashlightBeamCardEnabled = KZBoolForKey(d, @"flashlightBeamCardEnabled", YES);
    self.flashlightNoticeEnabled = KZBoolForKey(d, @"flashlightNoticeEnabled", YES);
    self.chargingNoticeEnabled = KZBoolForKey(d, @"chargingNoticeEnabled", YES);
    self.lowBatteryNoticeEnabled = KZBoolForKey(d, @"lowBatteryNoticeEnabled", YES);
    self.lowPowerNoticeEnabled = KZBoolForKey(d, @"lowPowerNoticeEnabled", YES);
    self.ringerNoticeEnabled = KZBoolForKey(d, @"ringerNoticeEnabled", YES);
    self.hideStockRingerHUD = KZBoolForKey(d, @"hideStockRingerHUD", YES);
    self.airplaneNoticeEnabled = KZBoolForKey(d, @"airplaneNoticeEnabled", YES);
    self.focusNoticeEnabled = KZBoolForKey(d, @"focusNoticeEnabled", YES);
    self.audioRouteNoticeEnabled = KZBoolForKey(d, @"audioRouteNoticeEnabled", YES);
    self.screenRecordingIndicatorEnabled = KZBoolForKey(d, @"screenRecordingIndicatorEnabled", YES);
    self.callIndicatorEnabled = KZBoolForKey(d, @"callIndicatorEnabled", YES);
    self.hideStockCallBanner = KZBoolForKey(d, @"hideStockCallBanner", YES);
    self.touchIDNoticeEnabled = KZBoolForKey(d, @"touchIDNoticeEnabled", YES);
    self.clipboardNoticeEnabled = KZBoolForKey(d, @"clipboardNoticeEnabled", YES);
    self.hideDuringNotifications = KZBoolForKey(d, @"hideDuringNotifications", YES);
    self.noticeDuration = MAX(1.2, MIN(6.0, KZFloatForKey(d, @"noticeDuration", 2.3)));

    self.singleTapAction = (KZIslandGestureAction)KZIntForKey(d, @"singleTapAction", KZIslandGestureActionExpandCollapse);
    self.doubleTapAction = (KZIslandGestureAction)KZIntForKey(d, @"doubleTapAction", KZIslandGestureActionQuickActions);
    self.longPressAction = (KZIslandGestureAction)KZIntForKey(d, @"longPressAction", KZIslandGestureActionFlashlightCard);
    self.swipeTracksEnabled = KZBoolForKey(d, @"swipeTracksEnabled", YES);
    self.swipeUpDismissEnabled = KZBoolForKey(d, @"swipeUpDismissEnabled", YES);
    self.hapticEnabled = KZBoolForKey(d, @"hapticEnabled", YES);
}

@end
