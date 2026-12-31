#import "KZIslandPrefs.h"
#import <CoreFoundation/CoreFoundation.h>

NSString *const kKZIslandPrefsDomain = @"com.kz.kzisland";
NSString *const kKZIslandPrefsChangedNotification = @"com.kz.kzisland/ReloadPrefs";
NSString *const kKZIslandToggleExpandNotification = @"com.kz.kzisland/ToggleExpand";

@interface KZIslandPrefs ()
@property (nonatomic, assign) BOOL enabled;

@property (nonatomic, assign) KZIslandIdleStyle idleStyle;
@property (nonatomic, assign) BOOL useBlur;
@property (nonatomic, assign) BOOL albumTintEnabled;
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

@property (nonatomic, assign) BOOL nowPlayingEnabled;
@property (nonatomic, assign) BOOL visualizerEnabled;
@property (nonatomic, assign) BOOL volumeHUDEnabled;
@property (nonatomic, assign) BOOL hideStockVolumeHUD;
@property (nonatomic, assign) BOOL chargingNoticeEnabled;
@property (nonatomic, assign) BOOL lowPowerNoticeEnabled;
@property (nonatomic, assign) BOOL ringerNoticeEnabled;
@property (nonatomic, assign) BOOL airplaneNoticeEnabled;
@property (nonatomic, assign) BOOL flashlightNoticeEnabled;
@property (nonatomic, assign) BOOL audioRouteNoticeEnabled;
@property (nonatomic, assign) BOOL screenRecordingIndicatorEnabled;
@property (nonatomic, assign) BOOL callIndicatorEnabled;
@property (nonatomic, assign) BOOL notificationPeekEnabled;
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
    if ([val respondsToSelector:@selector(boolValue)]) {
        return [val boolValue];
    }
    return fallback;
}

static NSInteger KZIntForKey(NSDictionary *dict, NSString *key, NSInteger fallback) {
    id val = dict[key];
    if ([val respondsToSelector:@selector(integerValue)]) {
        return [val integerValue];
    }
    return fallback;
}

static CGFloat KZFloatForKey(NSDictionary *dict, NSString *key, CGFloat fallback) {
    id val = dict[key];
    if ([val respondsToSelector:@selector(doubleValue)]) {
        return (CGFloat)[val doubleValue];
    }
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
    if (!keys) {
        return @{};
    }

    CFDictionaryRef cfDict = CFPreferencesCopyMultiple(keys, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFRelease(keys);
    if (!cfDict) {
        return @{};
    }

    NSDictionary *result = [(__bridge NSDictionary *)cfDict copy];
    CFRelease(cfDict);
    return result ?: @{};
}

- (void)reload {
    NSDictionary *d = [self loadDictionary];

    self.enabled = KZBoolForKey(d, @"enabled", YES);

    // Defaults tailored for iPhone 7 (375x667 pt, non-notched)
    self.idleStyle = (KZIslandIdleStyle)KZIntForKey(d, @"idleStyle", KZIslandIdleStyleMiniClock);
    self.useBlur = KZBoolForKey(d, @"useBlur", NO);
    self.albumTintEnabled = KZBoolForKey(d, @"albumTintEnabled", YES);
    self.pillWidth = MAX(80.0, MIN(220.0, KZFloatForKey(d, @"pillWidth", 120.0)));
    self.pillHeight = MAX(22.0, MIN(48.0, KZFloatForKey(d, @"pillHeight", 28.0)));
    self.offsetY = MAX(0.0, MIN(60.0, KZFloatForKey(d, @"offsetY", 4.0)));
    self.offsetX = MAX(-80.0, MIN(80.0, KZFloatForKey(d, @"offsetX", 0.0)));
    self.cornerRadius = MAX(8.0, MIN(30.0, KZFloatForKey(d, @"cornerRadius", 14.0)));
    self.backgroundAlpha = MAX(0.5, MIN(1.0, KZFloatForKey(d, @"backgroundAlpha", 0.98)));
    self.hideInLandscape = KZBoolForKey(d, @"hideInLandscape", YES);
    self.showOnLockScreen = KZBoolForKey(d, @"showOnLockScreen", YES);
    self.hideInScreenshots = KZBoolForKey(d, @"hideInScreenshots", NO);
    self.showSubtleBorder = KZBoolForKey(d, @"showSubtleBorder", YES);

    self.nowPlayingEnabled = KZBoolForKey(d, @"nowPlayingEnabled", YES);
    self.visualizerEnabled = KZBoolForKey(d, @"visualizerEnabled", YES);
    self.volumeHUDEnabled = KZBoolForKey(d, @"volumeHUDEnabled", YES);
    self.hideStockVolumeHUD = KZBoolForKey(d, @"hideStockVolumeHUD", YES);
    self.chargingNoticeEnabled = KZBoolForKey(d, @"chargingNoticeEnabled", YES);
    self.lowPowerNoticeEnabled = KZBoolForKey(d, @"lowPowerNoticeEnabled", YES);
    self.ringerNoticeEnabled = KZBoolForKey(d, @"ringerNoticeEnabled", YES);
    self.airplaneNoticeEnabled = KZBoolForKey(d, @"airplaneNoticeEnabled", YES);
    self.flashlightNoticeEnabled = KZBoolForKey(d, @"flashlightNoticeEnabled", YES);
    self.audioRouteNoticeEnabled = KZBoolForKey(d, @"audioRouteNoticeEnabled", YES);
    self.screenRecordingIndicatorEnabled = KZBoolForKey(d, @"screenRecordingIndicatorEnabled", YES);
    self.callIndicatorEnabled = KZBoolForKey(d, @"callIndicatorEnabled", YES);
    self.notificationPeekEnabled = KZBoolForKey(d, @"notificationPeekEnabled", YES);
    self.noticeDuration = MAX(1.2, MIN(6.0, KZFloatForKey(d, @"noticeDuration", 2.4)));

    self.singleTapAction = (KZIslandGestureAction)KZIntForKey(d, @"singleTapAction", KZIslandGestureActionExpandCollapse);
    self.doubleTapAction = (KZIslandGestureAction)KZIntForKey(d, @"doubleTapAction", KZIslandGestureActionOpenApp);
    self.longPressAction = (KZIslandGestureAction)KZIntForKey(d, @"longPressAction", KZIslandGestureActionToggleFlashlight);
    self.swipeTracksEnabled = KZBoolForKey(d, @"swipeTracksEnabled", YES);
    self.swipeUpDismissEnabled = KZBoolForKey(d, @"swipeUpDismissEnabled", YES);
    self.hapticEnabled = KZBoolForKey(d, @"hapticEnabled", YES);
}

@end
