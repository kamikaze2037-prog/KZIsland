#import "KZIslandFlashlightView.h"

@interface KZIslandFlashlightView () <UIGestureRecognizerDelegate>
@property (nonatomic, assign) NSUInteger level;
@property (nonatomic, assign) float brightness;

@property (nonatomic, strong) UIView *beamContainer;
@property (nonatomic, strong) CAShapeLayer *beamMaskLayer;
@property (nonatomic, strong) CAGradientLayer *beamVerticalGradient;
@property (nonatomic, strong) CAGradientLayer *beamSoftEdges;
@property (nonatomic, strong) CAGradientLayer *torchGlowLayer;

@property (nonatomic, strong) CAShapeLayer *dottedArcLayer;
@property (nonatomic, strong) CAShapeLayer *activeArcLayer;
@property (nonatomic, strong) UIButton *powerButton;
@property (nonatomic, strong) UIImageView *sunIconView;
@property (nonatomic, strong) UILabel *percentLabel;
@property (nonatomic, strong) UIButton *torchButton;
@property (nonatomic, strong) UILabel *hintLabel;
@end

@implementation KZIslandFlashlightView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _level = 0;
        _brightness = 0.0f;
        self.clipsToBounds = YES;
        self.backgroundColor = [UIColor blackColor];
        self.userInteractionEnabled = YES;

        [self setupBeamLayers];
        [self setupArcsAndControls];

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
        pan.maximumNumberOfTouches = 1;
        pan.cancelsTouchesInView = YES;
        pan.delegate = self;
        [self addGestureRecognizer:pan];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTapOnBeam:)];
        tap.delegate = self;
        [self addGestureRecognizer:tap];

        [self updateWithBrightness:0.0f animated:NO];
    }
    return self;
}

- (void)setupBeamLayers {
    // Soft circular glow behind torch head
    self.torchGlowLayer = [CAGradientLayer layer];
    self.torchGlowLayer.type = kCAGradientLayerRadial;
    self.torchGlowLayer.startPoint = CGPointMake(0.5, 0.5);
    self.torchGlowLayer.endPoint = CGPointMake(1.0, 1.0);
    self.torchGlowLayer.colors = @[
        (id)[UIColor colorWithRed:0.96 green:0.97 blue:1.0 alpha:0.42].CGColor,
        (id)[UIColor colorWithRed:0.86 green:0.90 blue:1.0 alpha:0.14].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor
    ];
    [self.layer addSublayer:self.torchGlowLayer];

    self.beamContainer = [[UIView alloc] init];
    self.beamContainer.userInteractionEnabled = NO;
    self.beamContainer.backgroundColor = [UIColor clearColor];
    [self addSubview:self.beamContainer];

    self.beamMaskLayer = [CAShapeLayer layer];
    self.beamContainer.layer.mask = self.beamMaskLayer;

    // Subtle horizontal softness (refined warm-white center, soft neutral-cool edges)
    self.beamSoftEdges = [CAGradientLayer layer];
    self.beamSoftEdges.startPoint = CGPointMake(0.0, 0.5);
    self.beamSoftEdges.endPoint = CGPointMake(1.0, 0.5);
    self.beamSoftEdges.colors = @[
        (id)[UIColor colorWithRed:0.92 green:0.82 blue:0.74 alpha:0.0].CGColor,
        (id)[UIColor colorWithRed:0.98 green:0.94 blue:0.90 alpha:0.32].CGColor,
        (id)[UIColor colorWithRed:0.96 green:0.98 blue:1.00 alpha:0.56].CGColor,
        (id)[UIColor colorWithRed:0.78 green:0.88 blue:1.00 alpha:0.30].CGColor,
        (id)[UIColor colorWithRed:0.65 green:0.78 blue:1.00 alpha:0.0].CGColor
    ];
    self.beamSoftEdges.locations = @[@0.0, @0.24, @0.50, @0.76, @1.0];
    [self.beamContainer.layer addSublayer:self.beamSoftEdges];

    // Smooth vertical fade mask
    self.beamVerticalGradient = [CAGradientLayer layer];
    self.beamVerticalGradient.startPoint = CGPointMake(0.5, 1.0);
    self.beamVerticalGradient.endPoint = CGPointMake(0.5, 0.0);
    self.beamVerticalGradient.colors = @[
        (id)[UIColor colorWithWhite:1.0 alpha:0.95].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.50].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.14].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor
    ];
    self.beamVerticalGradient.locations = @[@0.0, @0.35, @0.76, @1.0];
    self.beamSoftEdges.mask = self.beamVerticalGradient;
}

- (void)setupArcsAndControls {
    // Delicate outer dotted arc
    self.dottedArcLayer = [CAShapeLayer layer];
    self.dottedArcLayer.fillColor = [UIColor clearColor].CGColor;
    self.dottedArcLayer.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.32].CGColor;
    self.dottedArcLayer.lineWidth = 1.8;
    self.dottedArcLayer.lineCap = kCALineCapRound;
    self.dottedArcLayer.lineDashPattern = @[@0.4, @5.6];
    [self.layer addSublayer:self.dottedArcLayer];

    // Crisp glowing white active brightness arc
    self.activeArcLayer = [CAShapeLayer layer];
    self.activeArcLayer.fillColor = [UIColor clearColor].CGColor;
    self.activeArcLayer.strokeColor = [UIColor colorWithRed:0.96 green:0.97 blue:1.0 alpha:0.96].CGColor;
    self.activeArcLayer.lineWidth = 2.6;
    self.activeArcLayer.lineCap = kCALineCapRound;
    [self.layer addSublayer:self.activeArcLayer];

    // Top-right compact Power button (explicitly turns OFF cleanly!)
    self.powerButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.powerButton.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.14];
    self.powerButton.tintColor = [UIColor whiteColor];
    self.powerButton.layer.cornerRadius = 15.0;
    UIImageSymbolConfiguration *pCfg = [UIImageSymbolConfiguration configurationWithPointSize:13.5 weight:UIImageSymbolWeightSemibold];
    UIImage *powerImg = [[UIImage systemImageNamed:@"power" withConfiguration:pCfg] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    [self.powerButton setImage:powerImg forState:UIControlStateNormal];
    [self.powerButton addTarget:self action:@selector(handlePowerTap) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:self.powerButton];

    // Top-left minimal sun icon + % readout
    UIImageSymbolConfiguration *sCfg = [UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightMedium];
    self.sunIconView = [[UIImageView alloc] initWithImage:[[UIImage systemImageNamed:@"sun.max.fill" withConfiguration:sCfg] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
    self.sunIconView.tintColor = [UIColor colorWithWhite:1.0 alpha:0.78];
    self.sunIconView.contentMode = UIViewContentModeScaleAspectFit;
    [self addSubview:self.sunIconView];

    self.percentLabel = [[UILabel alloc] init];
    self.percentLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightSemibold];
    self.percentLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.80];
    self.percentLabel.textAlignment = NSTextAlignmentLeft;
    [self addSubview:self.percentLabel];

    // Centered glowing torch button (tapping turns OFF/ON!)
    self.torchButton = [UIButton buttonWithType:UIButtonTypeCustom];
    UIImageSymbolConfiguration *tCfg = [UIImageSymbolConfiguration configurationWithPointSize:34 weight:UIImageSymbolWeightMedium];
    UIImage *tImg = [[UIImage systemImageNamed:@"flashlight.on.fill" withConfiguration:tCfg] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    [self.torchButton setImage:tImg forState:UIControlStateNormal];
    self.torchButton.tintColor = [UIColor whiteColor];
    [self.torchButton addTarget:self action:@selector(handleTorchTap) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:self.torchButton];

    self.hintLabel = [[UILabel alloc] init];
    self.hintLabel.font = [UIFont systemFontOfSize:10 weight:UIFontWeightMedium];
    self.hintLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.44];
    self.hintLabel.textAlignment = NSTextAlignmentCenter;
    self.hintLabel.text = @"Vuốt chỉnh sáng • Chạm đèn để tắt";
    [self addSubview:self.hintLabel];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat h = CGRectGetHeight(self.bounds);
    if (w <= 0 || h <= 0) return;

    CGFloat cx = w * 0.5;
    CGFloat torchCenterY = h - 46.0;
    CGFloat torchSize = 52.0;

    // Top row: left sun + %, right power button
    self.sunIconView.frame = CGRectMake(16.0, 20.0, 14.0, 14.0);
    self.percentLabel.frame = CGRectMake(34.0, 19.0, 52.0, 16.0);
    self.powerButton.frame = CGRectMake(w - 44.0, 13.0, 30.0, 30.0);

    // Bottom torch & hint
    self.torchButton.frame = CGRectMake(cx - torchSize * 0.5, torchCenterY - torchSize * 0.5, torchSize, torchSize);
    self.hintLabel.frame = CGRectMake(14.0, h - 19.0, w - 28.0, 13.0);

    CGFloat haloSize = 96.0;
    self.torchGlowLayer.frame = CGRectMake(cx - haloSize * 0.5, torchCenterY - haloSize * 0.5 - 4.0, haloSize, haloSize);

    // Symmetrical arcs centered cleanly inside compact card
    CGFloat frac = MAX(0.06f, self.brightness);
    CGFloat outerRadius = 112.0;
    CGPoint arcCenter = CGPointMake(cx, 38.0 + outerRadius);

    UIBezierPath *dotted = [UIBezierPath bezierPathWithArcCenter:arcCenter
                                                          radius:outerRadius
                                                      startAngle:-M_PI_2 - 0.72
                                                        endAngle:-M_PI_2 + 0.72
                                                       clockwise:YES];
    self.dottedArcLayer.path = dotted.CGPath;

    CGFloat innerRadius = outerRadius - 8.0;
    CGFloat innerSpan = 0.16 + 0.54 * frac;
    UIBezierPath *active = [UIBezierPath bezierPathWithArcCenter:arcCenter
                                                          radius:innerRadius
                                                      startAngle:-M_PI_2 - innerSpan
                                                        endAngle:-M_PI_2 + innerSpan
                                                       clockwise:YES];
    self.activeArcLayer.path = active.CGPath;

    // Refined smooth light cone beam from torch head up toward the arc
    CGFloat beamTopY = 44.0;
    CGFloat beamBottomY = torchCenterY - 14.0;
    CGFloat beamH = MAX(28.0, beamBottomY - beamTopY);
    CGFloat beamTopHalfW = MIN(w * 0.44, 34.0 + 62.0 * frac);
    CGFloat beamBotHalfW = 10.0;

    self.beamContainer.frame = CGRectMake(0, beamTopY, w, beamH + 4.0);
    self.beamSoftEdges.frame = self.beamContainer.bounds;
    self.beamVerticalGradient.frame = self.beamSoftEdges.bounds;

    UIBezierPath *cone = [UIBezierPath bezierPath];
    [cone moveToPoint:CGPointMake(cx - beamBotHalfW, beamH)];
    [cone addLineToPoint:CGPointMake(cx - beamTopHalfW, 10.0)];
    [cone addQuadCurveToPoint:CGPointMake(cx + beamTopHalfW, 10.0) controlPoint:CGPointMake(cx, -8.0)];
    [cone addLineToPoint:CGPointMake(cx + beamBotHalfW, beamH)];
    [cone closePath];
    self.beamMaskLayer.path = cone.CGPath;
}

- (void)updateWithLevel:(NSUInteger)level animated:(BOOL)animated {
    float bri = (level == 0) ? 0.0f : (float)MIN(4, level) / 4.0f;
    [self updateWithBrightness:bri animated:animated];
}

- (void)updateWithBrightness:(float)brightness animated:(BOOL)animated {
    float clamped = MAX(0.0f, MIN(1.0f, brightness));
    self.brightness = clamped;
    self.level = (clamped <= 0.01f) ? 0 : (NSUInteger)MAX(1, MIN(4, llroundf(clamped * 4.0f)));
    BOOL isOn = (clamped > 0.01f);

    UIImageSymbolConfiguration *tCfg = [UIImageSymbolConfiguration configurationWithPointSize:34 weight:UIImageSymbolWeightMedium];
    UIImage *tImg = [[UIImage systemImageNamed:(isOn ? @"flashlight.on.fill" : @"flashlight.off.fill") withConfiguration:tCfg] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    [self.torchButton setImage:tImg forState:UIControlStateNormal];

    self.percentLabel.text = isOn ? [NSString stringWithFormat:@"%d%%", (int)llroundf(clamped * 100.0f)] : @"Tắt";
    self.hintLabel.text = isOn ? @"Vuốt chỉnh sáng • Chạm đèn để tắt" : @"Đèn pin đang tắt • Chạm để bật";

    void (^apply)(void) = ^{
        self.beamContainer.alpha = isOn ? (0.30 + 0.70 * clamped) : 0.0;
        self.torchGlowLayer.opacity = isOn ? (float)(0.20 + 0.80 * clamped) : 0.0f;
        self.activeArcLayer.opacity = isOn ? 1.0f : 0.20f;
        self.powerButton.backgroundColor = isOn ? [UIColor colorWithRed:1.0 green:0.27 blue:0.23 alpha:0.26] : [UIColor colorWithWhite:1.0 alpha:0.12];
        self.powerButton.tintColor = isOn ? [UIColor colorWithRed:1.0 green:0.42 blue:0.38 alpha:1.0] : [UIColor whiteColor];
        self.torchButton.tintColor = isOn ? [UIColor whiteColor] : [UIColor colorWithWhite:0.45 alpha:1.0];
        self.sunIconView.alpha = isOn ? (0.45 + 0.55 * clamped) : 0.28;
        [self setNeedsLayout];
        [self layoutIfNeeded];
    };

    if (animated) {
        [UIView animateWithDuration:0.16 animations:apply];
    } else {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        apply();
        [CATransaction commit];
    }
}

#pragma mark - Touch & Gestures (Strict button exclusion!)

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    CGPoint pt = [touch locationInView:self];
    if (CGRectContainsPoint(CGRectInset(self.powerButton.frame, -10.0, -10.0), pt)) return NO;
    if (CGRectContainsPoint(CGRectInset(self.torchButton.frame, -8.0, -8.0), pt)) return NO;
    UIView *v = touch.view;
    while (v && v != self) {
        if ([v isKindOfClass:[UIControl class]]) return NO;
        v = v.superview;
    }
    return YES;
}

- (void)applyBrightnessFromPoint:(CGPoint)loc {
    CGFloat h = MAX(1.0, CGRectGetHeight(self.bounds));
    float normY = 1.0f - (float)MAX(0.0, MIN(1.0, (loc.y - 34.0) / (h - 102.0)));
    float targetBri = MAX(0.08f, MIN(1.0f, normY));
    [self updateWithBrightness:targetBri animated:NO];
    if ([self.delegate respondsToSelector:@selector(flashlightViewDidChangeBrightness:level:)]) {
        [self.delegate flashlightViewDidChangeBrightness:targetBri level:self.level];
    }
}

- (void)handlePan:(UIPanGestureRecognizer *)gr {
    if (gr.state == UIGestureRecognizerStateBegan || gr.state == UIGestureRecognizerStateChanged) {
        [self applyBrightnessFromPoint:[gr locationInView:self]];
    }
}

- (void)handleTapOnBeam:(UITapGestureRecognizer *)gr {
    [self applyBrightnessFromPoint:[gr locationInView:self]];
}

- (void)handlePowerTap {
    if ([self.delegate respondsToSelector:@selector(flashlightViewDidRequestPowerOff)]) {
        [self.delegate flashlightViewDidRequestPowerOff];
    } else if ([self.delegate respondsToSelector:@selector(flashlightViewDidTogglePower)]) {
        [self.delegate flashlightViewDidTogglePower];
    }
}

- (void)handleTorchTap {
    if ([self.delegate respondsToSelector:@selector(flashlightViewDidTogglePower)]) {
        [self.delegate flashlightViewDidTogglePower];
    }
}

@end
