#import <UIKit/UIKit.h>

@interface KZIslandAudioVisualizer : UIView

@property (nonatomic, strong) UIColor *barColor;
@property (nonatomic, assign, readonly, getter=isAnimating) BOOL animating;

- (void)startAnimating;
- (void)stopAnimating;

@end
