#import <UIKit/UIKit.h>

@interface KZIslandRootViewController : UIViewController
@end

@interface KZIslandWindow : UIWindow
@property (nonatomic, weak) UIView *interactiveView;
@property (nonatomic, weak) UIView *secondaryInteractiveView;
@property (nonatomic, assign) BOOL passThroughEnabled;
@end
