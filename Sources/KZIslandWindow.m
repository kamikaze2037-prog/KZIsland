#import "KZIslandWindow.h"

@implementation KZIslandRootViewController

- (BOOL)shouldAutorotate {
    return YES;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskAll;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (BOOL)prefersStatusBarHidden {
    return NO;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    self.view.userInteractionEnabled = YES;
}

@end

@implementation KZIslandWindow

- (BOOL)_canAffectStatusBarAppearance {
    return NO;
}

- (BOOL)_shouldCreateContextAsSecure {
    return YES;
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (!self.passThroughEnabled || !self.interactiveView || self.interactiveView.hidden || self.interactiveView.alpha < 0.05) {
        return NO;
    }
    CGPoint converted = [self convertPoint:point toView:self.interactiveView];
    return [self.interactiveView pointInside:converted withEvent:event];
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!self.passThroughEnabled || !self.interactiveView || self.interactiveView.hidden || self.interactiveView.alpha < 0.05) {
        return nil;
    }
    CGPoint converted = [self convertPoint:point toView:self.interactiveView];
    if (![self.interactiveView pointInside:converted withEvent:event]) {
        return nil;
    }
    return [self.interactiveView hitTest:converted withEvent:event];
}

@end
