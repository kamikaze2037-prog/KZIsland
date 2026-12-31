#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

FOUNDATION_EXPORT NSString *const kKZIslandPrefsDomain;
FOUNDATION_EXPORT NSString *const kKZIslandPrefsChangedNotification;
FOUNDATION_EXPORT NSString *const kKZIslandToggleExpandNotification;
FOUNDATION_EXPORT NSString *const kKZIslandRespringNotification;

typedef NS_ENUM(NSInteger, KZIslandIdleStyle) {
    KZIslandIdleStyleBlackPill = 0,
    KZIslandIdleStyleMiniClock = 1,
    KZIslandIdleStyleClockBattery = 2,
    KZIslandIdleStyleDualCamera = 3,
    KZIslandIdleStyleAutoHide = 4,
};

typedef NS_ENUM(NSInteger, KZIslandNotchShape) {
    KZIslandShapePill = 0,          // Viên thuốc (Dynamic Island)
    KZIslandShapeNotch = 1,         // Tai thỏ (iPhone X–14)
    KZIslandShapeDot = 2,           // Chấm tròn (Punch-Hole)
    KZIslandShapeDualHole = 3,      // Chấm kép (Pill + Dot)
    KZIslandShapeWideBar = 4,       // Thanh rộng (Mini Bar)
    KZIslandShapeWaterdrop = 5,     // Giọt nước (Waterdrop)
};

typedef NS_ENUM(NSInteger, KZIslandCameraColor) {
    KZIslandCameraColorAppleNavy = 0,     // Xanh đậm Apple (mặc định)
    KZIslandCameraColorBlack = 1,         // Đen thuần OLED
    KZIslandCameraColorBlue = 2,          // Xanh dương
    KZIslandCameraColorGreen = 3,         // Xanh lá
    KZIslandCameraColorAmber = 4,         // Vàng / Cam
    KZIslandCameraColorPurple = 5,        // Tím
    KZIslandCameraColorSilver = 6,        // Trắng / Bạc
};

typedef NS_ENUM(NSInteger, KZIslandGestureAction) {
    KZIslandGestureActionNone = 0,
    KZIslandGestureActionExpandCollapse = 1,
    KZIslandGestureActionOpenApp = 2,
    KZIslandGestureActionToggleFlashlight = 3,
    KZIslandGestureActionPlayPause = 4,
    KZIslandGestureActionNextTrack = 5,
    KZIslandGestureActionOpenSettings = 6,
    KZIslandGestureActionQuickActions = 7,
    KZIslandGestureActionFlashlightCard = 8,
    KZIslandGestureActionQuickTimer = 9,
    KZIslandGestureActionScreenshot = 10,
};

@interface KZIslandPrefs : NSObject

@property (nonatomic, assign, readonly) BOOL enabled;

// Appearance & Shapes (OLED Black only)
@property (nonatomic, assign, readonly) KZIslandNotchShape notchShape;
@property (nonatomic, assign, readonly) KZIslandIdleStyle idleStyle;
@property (nonatomic, assign, readonly) KZIslandCameraColor cameraDotColor;
@property (nonatomic, assign, readonly) BOOL mergeCameraWithClock;
@property (nonatomic, assign, readonly) BOOL alwaysShowClock;
@property (nonatomic, assign, readonly) BOOL albumTintEnabled;
@property (nonatomic, assign, readonly) CGFloat globalScale;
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
@property (nonatomic, assign, readonly) BOOL splitBubbleEnabled;

// Activities & iOS 26 Features
@property (nonatomic, assign, readonly) BOOL nowPlayingEnabled;
@property (nonatomic, assign, readonly) BOOL visualizerEnabled;
@property (nonatomic, assign, readonly) BOOL volumeHUDEnabled;
@property (nonatomic, assign, readonly) BOOL hideStockVolumeHUD;
@property (nonatomic, assign, readonly) BOOL brightnessHUDEnabled;
@property (nonatomic, assign, readonly) BOOL flashlightBeamCardEnabled;
@property (nonatomic, assign, readonly) BOOL flashlightNoticeEnabled;
@property (nonatomic, assign, readonly) BOOL chargingNoticeEnabled;
@property (nonatomic, assign, readonly) BOOL lowBatteryNoticeEnabled;
@property (nonatomic, assign, readonly) BOOL lowPowerNoticeEnabled;
@property (nonatomic, assign, readonly) BOOL ringerNoticeEnabled;
@property (nonatomic, assign, readonly) BOOL hideStockRingerHUD;
@property (nonatomic, assign, readonly) BOOL airplaneNoticeEnabled;
@property (nonatomic, assign, readonly) BOOL focusNoticeEnabled;
@property (nonatomic, assign, readonly) BOOL audioRouteNoticeEnabled;
@property (nonatomic, assign, readonly) BOOL screenRecordingIndicatorEnabled;
@property (nonatomic, assign, readonly) BOOL callIndicatorEnabled;
@property (nonatomic, assign, readonly) BOOL hideStockCallBanner;
@property (nonatomic, assign, readonly) BOOL touchIDNoticeEnabled;
@property (nonatomic, assign, readonly) BOOL clipboardNoticeEnabled;
@property (nonatomic, assign, readonly) BOOL hideDuringNotifications;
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
