#import "KZIslandFlashlightView.h"

@interface KZIslandFlashlightView ()
@property (nonatomic, assign) NSUInteger level;
@property (nonatomic, strong) CAGradientLayer *beamGradient;
@property (nonatomic, strong) CAShapeLayer *beamMask;
@property (nonatomic, strong) CAShapeLayer *dottedArcLayer;
@property (nonatomic, strong) CAShapeLayer *activeArcLayer;
@property (nonatomic, strong) UIImageView *sunIconView;
@property (nonatomic, strong) UIButton *torchButton;
@property (nonatomic, strong) UILabel *levelLabel;
@property (nonatomic, assign) CGFloat beamSpread; // 0.35 .. 1.0
@end

@implementation KZIslandFlashlightView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _level = 0;
        _beamSpread = 0.65;
        self.clipsToBounds = YES;
        self.userInteractionEnabled = YES;

        // Glowing cone beam gradient
        self.beamGradient = [CAGradientLayer layer];
        self.beamGradient.startPoint = CGPointMake(0.5, 1.0);
        self.beamGradient.endPoint = CGPointMake(0.5, 0.0);
        self.beamGradient.colors = @[
            (id)[UIColor colorWithRed:0.86 green:0.89 blue:1.0 alpha:0.62].CGColor,
            (id)[UIColor colorWithRed:0.78 green:0.84 blue:1.0 alpha:0.22].CGColor,
            (id)[UIColor colorWithRed:0.75 green:0.82 blue:1.0 alpha:0.0].CGColor
        ];
        self.beamGradient.locations = @[@0.0, @0.45, @1.0];

        self.beamMask = [CAShapeLayer layer];
        self.beamGradient.mask = self.beamMask;
        [self.layer addSublayer:self.beamGradient];

        // iOS 18/26 dotted arc at top
        self.dottedArcLayer = [CAShapeLayer layer];
        self.dottedArcLayer.fillColor = [UIColor clearColor].CGColor;
        self.dottedArcLayer.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.28].CGColor;
        self.dottedArcLayer.lineWidth = 2.0;
        self.dottedArcLayer.lineCap = kCALineCapRound;
        self.dottedArcLayer.lineDashPattern = @[@0.5, @5.5];
        [self.layer addSublayer:self.dottedArcLayer];

        // Curved brightness arc slider bar
        self.activeArcLayer = [CAShapeLayer layer];
        self.activeArcLayer.fillColor = [UIColor clearColor].CGColor;
        self.activeArcLayer.strokeColor = [UIColor colorWithRed:0.85 green:0.89 blue:1.0 alpha:0.88].CGColor;
        self.activeArcLayer.lineWidth = 2.4;
        self.activeArcLayer.lineCap = kCALineCapRound;
        [self.layer addSublayer:self.activeArcLayer];

        // Small sun brightness glyph
        self.sunIconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"sun.max"]];
        self.sunIconView.tintColor = [UIColor colorWithWhite:1.0 alpha:0.55];
        self.sunIconView.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:self.sunIconView];

        // Torch button at bottom
        self.torchButton = [UIButton buttonWithType:UIButtonTypeSystem];
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:36 weight:UIImageSymbolWeightMedium];
        [self.torchButton setImage:[UIImage systemImageNamed:@"flashlight.on.fill" withConfiguration:cfg] forState:UIControlStateNormal];
        self.torchButton.tintColor = [UIColor colorWithRed:0.82 green:0.87 blue:1.0 alpha:1.0];
        [self.torchButton addTarget:self action:@selector(handleTorchTap) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:self.torchButton];

        // Subtle level label
        self.levelLabel = [[UILabel alloc] init];
        self.levelLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];
        self.levelLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.62];
        self.levelLabel.textAlignment = NSTextAlignmentCenter;
        [self addSubview:self.levelLabel];

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
        [self addGestureRecognizer:pan];

        [self updateWithLevel:0 animated:NO];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat h = CGRectGetHeight(self.bounds);
    if (w <= 0 || h <= 0) return;

    CGFloat cx = w * 0.5;
    CGFloat torchSize = 52.0;
    CGFloat torchCenterY = h - 42.0;

    self.torchButton.frame = CGRectMake(cx - torchSize * 0.5, torchCenterY - torchSize * 0.5, torchSize, torchSize);
    self.levelLabel.frame = CGRectMake(12, h - 19.0, w - 24.0, 14.0);
    self.sunIconView.frame = CGRectMake(cx + 38.0, 44.0, 14.0, 14.0);

    // Beam cone geometry
    CGFloat beamBottomY = torchCenterY - 18.0;
    CGFloat frac = (self.level > 0) ? (CGFloat)self.level / 4.0 : 0.0;
    CGFloat beamHeight = MAX(10.0, (beamBottomY - 22.0) * (0.45 + 0.55 * frac));
    CGFloat beamTopY = beamBottomY - beamHeight;
    CGFloat topHalfW = (24.0 + 38.0 * self.beamSpread) * (0.65 + 0.35 * frac);
    CGFloat botHalfW = 10.0;

    self.beamGradient.frame = CGRectMake(0, beamTopY, w, beamHeight + 6.0);

    UIBezierPath *cone = [UIBezierPath bezierPath];
    [cone moveToPoint:CGPointMake(cx - botHalfW, beamHeight)];
    [cone addLineToPoint:CGPointMake(cx - topHalfW, 0)];
    [cone addQuadCurveToPoint:CGPointMake(cx + topHalfW, 0) controlPoint:CGPointMake(cx, -12.0)];
    [cone addLineToPoint:CGPointMake(cx + botHalfW, beamHeight)];
    [cone closePath];
    self.beamMask.path = cone.CGPath;

    // Dotted arc near top
    CGFloat arcRadius = 86.0;
    CGPoint arcCenter = CGPointMake(cx, 28.0 + arcRadius);
    UIBezierPath *dotted = [UIBezierPath bezierPathWithArcCenter:arcCenter
                                                          radius:arcRadius
                                                      startAngle:-M_PI_2 - 0.38
                                                        endAngle:-M_PI_2 + 0.38
                                                       clockwise:YES];
    self.dottedArcLayer.path = dotted.CGPath;

    // Active brightness arc below dotted arc
    CGFloat activeY = beamTopY + 12.0;
    CGFloat activeRadius = 72.0;
    CGPoint activeCenter = CGPointMake(cx, MAX(38.0, activeY) + activeRadius);
    CGFloat halfSpan = 0.22 + 0.24 * frac;
    UIBezierPath *active = [UIBezierPath bezierPathWithArcCenter:activeCenter
                                                          radius:activeRadius
                                                      startAngle:-M_PI_2 - halfSpan
                                                        endAngle:-M_PI_2 + halfSpan
                                                       clockwise:YES];
    self.activeArcLayer.path = active.CGPath;
}

- (void)updateWithLevel:(NSUInteger)level animated:(BOOL)animated {
    self.level = MIN(4, level);
    BOOL isOn = (self.level > 0);
    CGFloat frac = (CGFloat)self.level / 4.0;

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:36 weight:UIImageSymbolWeightMedium];
    NSString *sym = isOn ? @"flashlight.on.fill" : @"flashlight.off.fill";
    [self.torchButton setImage:[UIImage systemImageNamed:sym withConfiguration:cfg] forState:UIControlStateNormal];

    self.levelLabel.text = isOn ? [NSString stringWithFormat:@"Độ sáng %lu/4 • Vuốt lên/xuống", (unsigned long)self.level]
                                : @"Đèn pin đang tắt • Chạm để bật";

    void (^apply)(void) = ^{
        self.beamGradient.opacity = isOn ? (float)(0.25 + 0.75 * frac) : 0.0f;
        self.activeArcLayer.opacity = isOn ? 1.0f : 0.18f;
        self.sunIconView.alpha = isOn ? (0.45 + 0.55 * frac) : 0.25;
        self.torchButton.tintColor = isOn
            ? [UIColor colorWithRed:0.86 green:0.90 blue:1.0 alpha:1.0]
            : [UIColor colorWithWhite:0.45 alpha:1.0];
        [self setNeedsLayout];
        [self layoutIfNeeded];
    };

    if (animated) {
        [UIView animateWithDuration:0.22 animations:apply];
    } else {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        apply();
        [CATransaction commit];
    }
}

- (void)handleTorchTap {
    if ([self.delegate respondsToSelector:@selector(flashlightViewDidTogglePower)]) {
        [self.delegate flashlightViewDidTogglePower];
    }
}

- (void)handlePan:(UIPanGestureRecognizer *)gr {
    CGPoint loc = [gr locationInView:self];
    CGFloat h = MAX(1.0, CGRectGetHeight(self.bounds));
    CGFloat w = MAX(1.0, CGRectGetWidth(self.bounds));

    // Vertical: top = brighter (4), bottom = dimmer (1)
    CGFloat normY = 1.0 - MAX(0.0, MIN(1.0, (loc.y - 20.0) / (h - 70.0)));
    NSUInteger newLevel = (NSUInteger)MAX(1, MIN(4, llround(normY * 4.0)));

    // Horizontal: adjusts visual beam spread just like iOS 18/26
    CGFloat normX = fabs((loc.x - w * 0.5) / (w * 0.5));
    self.beamSpread = 0.35 + 0.65 * MIN(1.0, normX);

    if (newLevel != self.level) {
        [self updateWithLevel:newLevel animated:YES];
        if ([self.delegate respondsToSelector:@selector(flashlightViewDidChangeLevel:)]) {
            [self.delegate flashlightViewDidChangeLevel:newLevel];
        }
    } else {
        [self setNeedsLayout];
    }
}

@end
