#import <UIKit/UIKit.h>

@protocol KZIslandFlashlightViewDelegate <NSObject>
- (void)flashlightViewDidChangeLevel:(NSUInteger)level;
- (void)flashlightViewDidTogglePower;
@end

@interface KZIslandFlashlightView : UIView

@property (nonatomic, weak) id<KZIslandFlashlightViewDelegate> delegate;
@property (nonatomic, assign, readonly) NSUInteger level; // 0..4
@property (nonatomic, assign, readonly) NSInteger colorIndex; // 0=WarmWhite, 1=Amber, 2=SoftGold

- (void)updateWithLevel:(NSUInteger)level animated:(BOOL)animated;

@end
