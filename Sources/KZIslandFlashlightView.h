#import <UIKit/UIKit.h>

@protocol KZIslandFlashlightViewDelegate <NSObject>
- (void)flashlightViewDidChangeLevel:(NSUInteger)level;
- (void)flashlightViewDidTogglePower;
@end

@interface KZIslandFlashlightView : UIView

@property (nonatomic, weak) id<KZIslandFlashlightViewDelegate> delegate;
@property (nonatomic, assign, readonly) NSUInteger level; // 0..4

- (void)updateWithLevel:(NSUInteger)level animated:(BOOL)animated;

@end
