#import "KZIslandAudioVisualizer.h"

static const NSUInteger kKZBarCount = 5;

@interface KZIslandAudioVisualizer ()
@property (nonatomic, strong) NSMutableArray<CALayer *> *bars;
@property (nonatomic, assign) BOOL animating;
@end

@implementation KZIslandAudioVisualizer

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        _barColor = [UIColor whiteColor];
        _bars = [NSMutableArray arrayWithCapacity:kKZBarCount];

        for (NSUInteger i = 0; i < kKZBarCount; i++) {
            CALayer *bar = [CALayer layer];
            bar.backgroundColor = _barColor.CGColor;
            bar.cornerRadius = 1.25;
            [self.layer addSublayer:bar];
            [_bars addObject:bar];
        }
    }
    return self;
}

- (void)setBarColor:(UIColor *)barColor {
    _barColor = barColor ?: [UIColor whiteColor];
    for (CALayer *bar in self.bars) {
        bar.backgroundColor = _barColor.CGColor;
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.bounds);
    CGFloat height = CGRectGetHeight(self.bounds);
    if (width <= 0 || height <= 0) return;

    CGFloat barWidth = 2.2;
    CGFloat totalBarWidth = barWidth * kKZBarCount;
    CGFloat spacing = MAX(1.0, (width - totalBarWidth) / (CGFloat)(kKZBarCount - 1));

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (NSUInteger i = 0; i < self.bars.count; i++) {
        CALayer *bar = self.bars[i];
        CGFloat x = i * (barWidth + spacing);
        CGFloat baseH = MAX(3.5, height * 0.28);
        bar.bounds = CGRectMake(0, 0, barWidth, baseH);
        bar.position = CGPointMake(x + barWidth * 0.5, height * 0.5);
        bar.cornerRadius = barWidth * 0.5;
    }
    [CATransaction commit];
}

- (void)startAnimating {
    if (self.animating) return;
    self.animating = YES;

    NSArray<NSNumber *> *durations = @[@0.46, @0.38, @0.52, @0.41, @0.48];
    NSArray<NSNumber *> *minScales = @[@0.35, @0.45, @0.30, @0.40, @0.35];
    NSArray<NSNumber *> *maxScales = @[@2.6,  @3.2,  @3.6,  @2.9,  @2.4];

    for (NSUInteger i = 0; i < self.bars.count; i++) {
        CALayer *bar = self.bars[i];
        [bar removeAnimationForKey:@"kzWave"];

        CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath:@"transform.scale.y"];
        anim.fromValue = minScales[i];
        anim.toValue = maxScales[i];
        anim.duration = durations[i].doubleValue;
        anim.autoreverses = YES;
        anim.repeatCount = HUGE_VALF;
        anim.timeOffset = i * 0.13;
        anim.removedOnCompletion = NO;
        anim.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [bar addAnimation:anim forKey:@"kzWave"];
    }
}

- (void)stopAnimating {
    self.animating = NO;
    for (CALayer *bar in self.bars) {
        [bar removeAnimationForKey:@"kzWave"];
        bar.transform = CATransform3DIdentity;
    }
}

@end
