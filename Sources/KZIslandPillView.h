#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, KZIslandMode) {
    KZIslandModeIdle = 0,
    KZIslandModeCompactMusic,
    KZIslandModeExpandedMusic,
    KZIslandModeNotice,
    KZIslandModeVolumeHUD,
    KZIslandModeBrightnessHUD,
    KZIslandModeActiveCall,
    KZIslandModeIncomingCall,
    KZIslandModeFlashlightCard,
    KZIslandModeTimerCompact,
    KZIslandModeTimerExpanded,
    KZIslandModeQuickActions,
};

@protocol KZIslandPillViewDelegate <NSObject>
@optional
- (void)islandPillDidTapPlayPause;
- (void)islandPillDidTapNext;
- (void)islandPillDidTapPrevious;
- (void)islandPillDidTapArtwork;
- (void)islandPillDidSeekToFraction:(float)fraction;
- (void)islandPillDidDragVolumeTo:(float)volume;
- (void)islandPillDidDragBrightnessTo:(float)brightness;
- (void)islandPillDidChangeFlashlightBrightness:(float)brightness level:(NSUInteger)level;
- (void)islandPillDidToggleFlashlight;
- (void)islandPillDidRequestFlashlightOff;
- (void)islandPillDidRequestDismissFlashlight;
- (void)islandPillDidStartQuickTimerSeconds:(NSTimeInterval)seconds;
- (void)islandPillDidToggleTimerPause;
- (void)islandPillDidCancelTimer;
- (void)islandPillDidTriggerQuickAction:(NSInteger)actionIndex;
- (void)islandPillDidAnswerCall;
- (void)islandPillDidDeclineCall;
@end

@interface KZIslandPillView : UIView

@property (nonatomic, weak) id<KZIslandPillViewDelegate> delegate;
@property (nonatomic, assign, readonly) KZIslandMode currentMode;

- (void)applyPreferencesAnimated:(BOOL)animated;
- (void)updateClockText:(NSString *)text batteryPercent:(NSInteger)batteryPct charging:(BOOL)charging;
- (void)updateIndicatorsWithFlashlightOn:(BOOL)flashlightOn recording:(BOOL)recording;

- (void)updateMediaTitle:(NSString *)title
                  artist:(NSString *)artist
                 artwork:(UIImage *)artwork
               isPlaying:(BOOL)isPlaying
                 elapsed:(NSTimeInterval)elapsed
                duration:(NSTimeInterval)duration
               routeName:(NSString *)routeName;

- (void)updatePlayingStateOnly:(BOOL)isPlaying;

- (void)configureNoticeWithSymbol:(NSString *)symbolName
                            color:(UIColor *)tintColor
                            title:(NSString *)title
                         subtitle:(NSString *)subtitle;

- (void)configureVolume:(float)volume muted:(BOOL)muted;
- (void)configureBrightness:(float)brightness;

- (void)configureActiveCallWithName:(NSString *)name durationText:(NSString *)durationText;
- (void)configureIncomingCallWithName:(NSString *)name;
- (void)configureFlashlightLevel:(NSUInteger)level animated:(BOOL)animated;
- (void)configureTimerRemaining:(NSTimeInterval)remaining total:(NSTimeInterval)total paused:(BOOL)paused;
- (void)updateQuickActionStatesFlashlight:(BOOL)flashOn muted:(BOOL)muted timerRunning:(BOOL)timerRunning;

- (void)transitionToMode:(KZIslandMode)mode animated:(BOOL)animated;
- (void)updateProgressElapsed:(NSTimeInterval)elapsed duration:(NSTimeInterval)duration;

- (CGSize)desiredSizeForMode:(KZIslandMode)mode containerWidth:(CGFloat)containerWidth;

@end
