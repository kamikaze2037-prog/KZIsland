#import <UIKit/UIKit.h>

@protocol KZIslandProgressBarDelegate <NSObject>
@optional
- (void)progressBarDidBeginScrubbing:(id)bar;
- (void)progressBar:(id)bar didScrubToFraction:(float)fraction;
- (void)progressBar:(id)bar didFinishScrubbingAtFraction:(float)fraction;
@end

@interface KZIslandProgressBar : UIControl

@property (nonatomic, weak) id<KZIslandProgressBarDelegate> delegate;
@property (nonatomic, assign) float progress; // 0.0 .. 1.0
@property (nonatomic, strong) UIColor *trackColor;
@property (nonatomic, strong) UIColor *fillColor;
@property (nonatomic, assign, readonly, getter=isScrubbing) BOOL scrubbing;

- (void)setProgress:(float)progress animated:(BOOL)animated;

@end
