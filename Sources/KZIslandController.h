#import <UIKit/UIKit.h>

@interface KZIslandController : NSObject

+ (instancetype)sharedInstance;

- (void)startIfNeeded;
- (void)reloadPreferences;
- (void)toggleExpanded;
- (void)handleMediaInfoDidChange;

- (void)handleRingerMuted:(BOOL)muted;
- (void)handleAirplaneModeChanged:(BOOL)enabled;
- (void)handleFlashlightLevelChanged:(NSUInteger)level;
- (void)handleLockStateChanged:(BOOL)locked;
- (void)handleNotificationWithAppID:(NSString *)bundleID
                              title:(NSString *)title
                               body:(NSString *)body
                               icon:(UIImage *)icon;

- (BOOL)shouldSuppressStockVolumeHUD;

@end
