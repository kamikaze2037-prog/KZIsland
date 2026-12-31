#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, KZIslandMode) {
    KZIslandModeIdle = 0,
    KZIslandModeCompactMusic,
    KZIslandModeExpandedMusic,
    KZIslandModeNotice,
    KZIslandModeVolumeHUD,
    KZIslandModeNotificationPeek,
    KZIslandModeActiveCall,
};

@protocol KZIslandPillViewDelegate <NSObject>
@optional
- (void)islandPillDidTapPlayPause;
- (void)islandPillDidTapNext;
- (void)islandPillDidTapPrevious;
- (void)islandPillDidTapArtwork;
- (void)islandPillDidSeekToFraction:(float)fraction;
- (void)islandPillDidTapNotice;
@end

@interface KZIslandPillView : UIView

@property (nonatomic, weak) id<KZIslandPillViewDelegate> delegate;
@property (nonatomic, assign, readonly) KZIslandMode currentMode;

- (void)applyPreferencesAnimated:(BOOL)animated;
- (void)updateClockText:(NSString *)text;
- (void)updateIndicatorsWithFlashlightOn:(BOOL)flashlightOn recording:(BOOL)recording;

- (void)updateMediaTitle:(NSString *)title
                  artist:(NSString *)artist
                 artwork:(UIImage *)artwork
               isPlaying:(BOOL)isPlaying
                 elapsed:(NSTimeInterval)elapsed
                duration:(NSTimeInterval)duration;

- (void)configureNoticeWithSymbol:(NSString *)symbolName
                            color:(UIColor *)tintColor
                            title:(NSString *)title
                         subtitle:(NSString *)subtitle;

- (void)configureVolume:(float)volume muted:(BOOL)muted;

- (void)configureNotificationWithAppIcon:(UIImage *)icon
                                   title:(NSString *)title
                                    body:(NSString *)body;

- (void)configureActiveCallWithName:(NSString *)name durationText:(NSString *)durationText;

- (void)transitionToMode:(KZIslandMode)mode animated:(BOOL)animated;
- (void)updateProgressElapsed:(NSTimeInterval)elapsed duration:(NSTimeInterval)duration;

- (CGSize)desiredSizeForMode:(KZIslandMode)mode containerWidth:(CGFloat)containerWidth;

@end
