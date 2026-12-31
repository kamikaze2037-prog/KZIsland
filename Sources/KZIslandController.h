#import <UIKit/UIKit.h>

@interface KZIslandController : NSObject

+ (instancetype)sharedInstance;

- (void)startIfNeeded;
- (void)reloadPreferences;
- (void)toggleExpanded;
- (void)handleMediaInfoDidChange;
- (void)handleDirectNowPlayingInfo:(NSDictionary *)info;
- (void)handleCapturedArtwork:(UIImage *)image;

- (void)handleHardwareVolume:(float)volume;
- (void)handleHardwareVolumeButtonDelta;
- (void)handleRingerMuted:(BOOL)muted;
- (void)handleAirplaneModeChanged:(BOOL)enabled;
- (void)handleFlashlightLevelChanged:(NSUInteger)level;
- (void)handleLockStateChanged:(BOOL)locked;
- (void)handleAuthStateChanged:(BOOL)isAuthenticated;
- (void)handleFocusChanged:(BOOL)enabled;
- (void)handleNotificationBannerWillPresent:(id)presentable manager:(id)manager;
- (void)handleNotificationBannerWillDismiss:(id)presentable manager:(id)manager;
- (void)handleAllNotificationBannersDismissed:(id)manager;

- (BOOL)shouldSuppressStockVolumeHUD;
- (BOOL)shouldSuppressStockRingerHUD;
- (BOOL)shouldSuppressStockCallBanner;

@end
