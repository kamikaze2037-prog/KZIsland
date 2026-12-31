#import "KZIslandWindow.h"
#import "KZIslandPrefs.h"

@implementation KZIslandRootViewController

- (BOOL)_canShowWhileLocked {
    return [KZIslandPrefs sharedPrefs].showOnLockScreen;
}

- (BOOL)shouldAutorotate { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAll; }
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }
- (BOOL)prefersStatusBarHidden { return NO; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    self.view.userInteractionEnabled = YES;
}

@end

@implementation KZIslandWindow

- (BOOL)_canAffectStatusBarAppearance { return NO; }
- (BOOL)_shouldCreateContextAsSecure { return YES; }

- (BOOL)kz_view:(UIView *)view containsWindowPoint:(CGPoint)point withEvent:(UIEvent *)event {
    if (!view || view.hidden || view.alpha < 0.05) return NO;
    CGPoint converted = [self convertPoint:point toView:view];
    return [view pointInside:converted withEvent:event];
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (!self.passThroughEnabled) return NO;
    if ([self kz_view:self.interactiveView containsWindowPoint:point withEvent:event]) return YES;
    if ([self kz_view:self.secondaryInteractiveView containsWindowPoint:point withEvent:event]) return YES;
    return NO;
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!self.passThroughEnabled) return nil;
    if ([self kz_view:self.secondaryInteractiveView containsWindowPoint:point withEvent:event]) {
        CGPoint converted = [self convertPoint:point toView:self.secondaryInteractiveView];
        return [self.secondaryInteractiveView hitTest:converted withEvent:event];
    }
    if ([self kz_view:self.interactiveView containsWindowPoint:point withEvent:event]) {
        CGPoint converted = [self convertPoint:point toView:self.interactiveView];
        return [self.interactiveView hitTest:converted withEvent:event];
    }
    return nil;
}

@end
