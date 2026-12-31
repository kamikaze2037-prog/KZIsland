#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <AVFoundation/AVFoundation.h>

#pragma mark - SpringBoard / Private Interfaces (Runtime Guarded)

@interface SpringBoard : UIApplication
- (id)_accessibilityFrontMostApplication;
- (BOOL)launchApplicationWithIdentifier:(NSString *)identifier suspended:(BOOL)suspended;
@end

@interface SBApplication : NSObject
@property (nonatomic, readonly) NSString *bundleIdentifier;
@property (nonatomic, readonly) NSString *displayName;
@end

@interface SBMediaController : NSObject
+ (instancetype)sharedInstance;
- (BOOL)isPlaying;
- (BOOL)isPaused;
- (BOOL)hasTrack;
- (SBApplication *)nowPlayingApplication;
- (BOOL)togglePlayPauseForEventSource:(long long)source;
- (BOOL)changeTrack:(int)offset eventSource:(long long)source;
- (void)setNowPlayingInfo:(id)info;
- (NSDictionary *)_nowPlayingInfo;
@end

@interface UIImage (KZPrivate)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)bundleID format:(int)format scale:(CGFloat)scale;
@end

@interface SBRingerControl : NSObject
- (BOOL)isRingerMuted;
- (BOOL)_accessibilityIsRingerMuted;
- (void)setRingerMuted:(BOOL)muted;
- (void)setRingerMuted:(BOOL)arg1 withFeedback:(BOOL)arg2 reason:(id)arg3 clientType:(unsigned int)arg4;
- (void)activateRingerHUD:(int)arg1 withInitialVolume:(float)arg2 fromSource:(unsigned long long)arg3;
- (void)activateRingerHUDForVolume:(float)arg1 withReason:(id)arg2;
@end

@interface SBRingerHUDViewController : UIViewController
- (void)setRingerSilent:(BOOL)silent;
- (void)presentForMuteSwitch:(BOOL)mute;
- (void)setVolume:(float)volume animated:(BOOL)animated forKeyPress:(BOOL)pressed;
@end

@interface SBRingerPillView : UIView
@end

@interface SBAirplaneModeController : NSObject
+ (instancetype)sharedInstance;
- (BOOL)isInAirplaneMode;
- (void)setInAirplaneMode:(BOOL)airplaneMode;
@end

@interface SBUIFlashlightController : NSObject
+ (instancetype)sharedInstance;
@property (nonatomic, readonly) NSUInteger level;
@property (nonatomic, readonly, getter=isAvailable) BOOL available;
- (void)setLevel:(NSUInteger)level withReason:(NSString *)reason;
- (void)turnFlashlightOnForReason:(NSString *)reason;
- (void)turnFlashlightOffForReason:(NSString *)reason;
@end

@interface SBVolumeHUDViewController : UIViewController
@end

@interface SBElasticVolumeViewController : UIViewController
@end

@interface SBVolumeHUDCoordinator : NSObject
- (void)_presentVolumeHUDWithVolume:(float)arg1 forCategory:(id)arg2;
- (void)presentVolumeHUDWithVolume:(float)arg1 forCategory:(id)arg2;
@end

@interface SBVolumeControl : NSObject
+ (instancetype)sharedInstance;
- (float)volumeStepUp;
- (float)volumeStepDown;
- (void)increaseVolume;
- (void)decreaseVolume;
- (float)getActiveCategoryVolume;
- (void)setActiveCategoryVolume:(float)arg1;
- (void)_presentVolumeHUDWithVolume:(float)arg1 mode:(int)arg2;
- (void)_presentVolumeHUDWithVolume:(float)arg1 forCategory:(id)arg2;
- (void)presentVolumeHUDWithVolume:(float)arg1 forCategory:(id)arg2;
@end

@interface AVSystemController : NSObject
+ (instancetype)sharedAVSystemController;
- (BOOL)setAttribute:(id)attribute forKey:(NSString *)key error:(NSError **)error;
- (BOOL)getVolume:(float *)volume forCategory:(NSString *)category;
- (BOOL)setVolumeTo:(float)volume forCategory:(NSString *)category;
@end

@interface SBLockScreenManager : NSObject
+ (instancetype)sharedInstance;
- (BOOL)isUILocked;
@end

@interface SBUIController : NSObject
+ (instancetype)sharedInstance;
- (BOOL)isOnAC;
- (int)batteryCapacityAsPercentage;
@end

@interface TUCall : NSObject
@property (nonatomic, readonly) NSString *displayName;
@property (nonatomic, readonly) NSString *displayFirstName;
@property (nonatomic, readonly) int status;
@property (nonatomic, readonly) NSTimeInterval callDuration;
@end

@interface TUCallCenter : NSObject
+ (instancetype)sharedInstance;
- (NSArray<TUCall *> *)currentCalls;
- (TUCall *)incomingCall;
- (TUCall *)frontmostCall;
@end

@interface SBLockStateAggregator : NSObject
+ (instancetype)sharedInstance;
- (NSUInteger)lockState;
@end

@interface MRUArtworkView : UIView
- (void)setArtworkImage:(UIImage *)image;
- (UIImage *)artworkImage;
@end

@interface MRPlaybackQueueRequest : NSObject
- (instancetype)initWithRange:(NSRange)range;
- (void)setIncludeMetadata:(BOOL)includeMetadata;
- (void)setArtworkWidth:(double)width;
- (void)setArtworkHeight:(double)height;
- (void)setIncludeSections:(BOOL)includeSections;
@end

@interface MRContentItemArtwork : NSObject
- (NSData *)imageData;
@end

@interface MRContentItem : NSObject
- (MRContentItemArtwork *)artwork;
@end

@interface MRPlaybackQueue : NSObject
- (NSArray<MRContentItem *> *)contentItems;
@end
