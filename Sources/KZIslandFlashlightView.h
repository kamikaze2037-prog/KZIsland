#import <UIKit/UIKit.h>

@protocol KZIslandFlashlightViewDelegate <NSObject>
- (void)flashlightViewDidChangeBrightness:(float)brightness level:(NSUInteger)level;
- (void)flashlightViewDidTogglePower;
- (void)flashlightViewDidRequestPowerOff;
- (void)flashlightViewDidRequestDismiss;
@end

@interface KZIslandFlashlightView : UIView

@property (nonatomic, weak) id<KZIslandFlashlightViewDelegate> delegate;
@property (nonatomic, assign, readonly) NSUInteger level; // 0..4
@property (nonatomic, assign, readonly) float brightness; // 0.0 .. 1.0

- (void)updateWithLevel:(NSUInteger)level animated:(BOOL)animated;
- (void)updateWithBrightness:(float)brightness animated:(BOOL)animated;
- (void)applyLightStyle:(BOOL)light primaryColor:(UIColor *)primary secondaryColor:(UIColor *)secondary accentColor:(UIColor *)accent;

@end
