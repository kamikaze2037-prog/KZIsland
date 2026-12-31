#import <UIKit/UIKit.h>

@protocol KZIslandFlashlightViewDelegate <NSObject>
- (void)flashlightViewDidChangeBrightness:(float)brightness level:(NSUInteger)level;
- (void)flashlightViewDidTogglePower;
@end

@interface KZIslandFlashlightView : UIView

@property (nonatomic, weak) id<KZIslandFlashlightViewDelegate> delegate;
@property (nonatomic, assign, readonly) NSUInteger level; // 0..4
@property (nonatomic, assign, readonly) float brightness; // 0.0 .. 1.0
@property (nonatomic, assign, readonly) NSInteger colorIndex; // 0=WarmWhite, 1=Amber, 2=SoftGold

- (void)updateWithLevel:(NSUInteger)level animated:(BOOL)animated;
- (void)updateWithBrightness:(float)brightness animated:(BOOL)animated;

@end
