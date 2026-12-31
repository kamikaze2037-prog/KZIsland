#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

FOUNDATION_EXPORT NSString *const kKZIslandPrefsDomain;
FOUNDATION_EXPORT NSString *const kKZIslandPrefsChangedNotification;
FOUNDATION_EXPORT NSString *const kKZIslandToggleExpandNotification;

typedef NS_ENUM(NSInteger, KZIslandIdleStyle) {
    KZIslandIdleStyleBlackPill = 0,
    KZIslandIdleStyleMiniClock = 1,
    KZIslandIdleStyleAutoHide = 2,
};

typedef NS_ENUM(NSInteger, KZIslandGestureAction) {
    KZIslandGestureActionNone = 0,
    KZIslandGestureActionExpandCollapse = 1,
    KZIslandGestureActionOpenApp = 2,
    KZIslandGestureActionToggleFlashlight = 3,
    KZIslandGestureActionPlayPause = 4,
    KZIslandGestureActionNextTrack = 5,
    KZIslandGestureActionOpenSettings = 6,
};

@interface KZIslandPrefs : NSObject

@property (nonatomic, assign, readonly) BOOL enabled;

// Appearance
@property (nonatomic, assign, readonly) KZIslandIdleStyle idleStyle;
@property (nonatomic, assign, readonly) BOOL useBlur;
@property (nonatomic, assign, readonly) BOOL albumTintEnabled;
@property (nonatomic, assign, readonly) CGFloat pillWidth;
@property (nonatomic, assign, readonly) CGFloat pillHeight;
@property (nonatomic, assign, readonly) CGFloat offsetY;
@property (nonatomic, assign, readonly) CGFloat offsetX;
@property (nonatomic, assign, readonly) CGFloat cornerRadius;
@property (nonatomic, assign, readonly) CGFloat backgroundAlpha;
@property (nonatomic, assign, readonly) BOOL hideInLandscape;
@property (nonatomic, assign, readonly) BOOL showOnLockScreen;
@property (nonatomic, assign, readonly) BOOL hideInScreenshots;
@property (nonatomic, assign, readonly) BOOL showSubtleBorder;

// Activities & Notices
@property (nonatomic, assign, readonly) BOOL nowPlayingEnabled;
@property (nonatomic, assign, readonly) BOOL visualizerEnabled;
@property (nonatomic, assign, readonly) BOOL volumeHUDEnabled;
@property (nonatomic, assign, readonly) BOOL hideStockVolumeHUD;
@property (nonatomic, assign, readonly) BOOL chargingNoticeEnabled;
@property (nonatomic, assign, readonly) BOOL lowPowerNoticeEnabled;
@property (nonatomic, assign, readonly) BOOL ringerNoticeEnabled;
@property (nonatomic, assign, readonly) BOOL airplaneNoticeEnabled;
@property (nonatomic, assign, readonly) BOOL flashlightNoticeEnabled;
@property (nonatomic, assign, readonly) BOOL audioRouteNoticeEnabled;
@property (nonatomic, assign, readonly) BOOL screenRecordingIndicatorEnabled;
@property (nonatomic, assign, readonly) BOOL callIndicatorEnabled;
@property (nonatomic, assign, readonly) BOOL notificationPeekEnabled;
@property (nonatomic, assign, readonly) NSTimeInterval noticeDuration;

// Gestures
@property (nonatomic, assign, readonly) KZIslandGestureAction singleTapAction;
@property (nonatomic, assign, readonly) KZIslandGestureAction doubleTapAction;
@property (nonatomic, assign, readonly) KZIslandGestureAction longPressAction;
@property (nonatomic, assign, readonly) BOOL swipeTracksEnabled;
@property (nonatomic, assign, readonly) BOOL swipeUpDismissEnabled;
@property (nonatomic, assign, readonly) BOOL hapticEnabled;

+ (instancetype)sharedPrefs;
- (void)reload;

@end
