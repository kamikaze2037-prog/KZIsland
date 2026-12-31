#import "KZIslandFlashlightView.h"

@interface KZIslandFlashlightView ()
@property (nonatomic, assign) NSUInteger level;
@property (nonatomic, assign) NSInteger colorIndex;

@property (nonatomic, strong) UIView *beamContainer;
@property (nonatomic, strong) CAShapeLayer *beamMaskLayer;
@property (nonatomic, strong) CAGradientLayer *prismGradient;    // Horizontal amber -> white -> cyan chromatic beam
@property (nonatomic, strong) CAGradientLayer *verticalFadeLayer; // Soft fade upward
@property (nonatomic, strong) CALayer *torchGlowLayer;

@property (nonatomic, strong) CAShapeLayer *dottedArcLayer;
@property (nonatomic, strong) CAShapeLayer *activeArcLayer;
@property (nonatomic, strong) UIButton *powerButton;
@property (nonatomic, strong) UIImageView *sunIconView;
@property (nonatomic, strong) UIButton *torchButton;
@property (nonatomic, strong) NSArray<UIButton *> *colorSwatches;
@end

@implementation KZIslandFlashlightView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _level = 0;
        _colorIndex = 0;
        self.clipsToBounds = YES;
        self.backgroundColor = [UIColor blackColor];
        self.userInteractionEnabled = YES;

        [self setupBeamLayers];
        [self setupArcsAndControls];
        [self setupColorSwatches];

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
        [self addGestureRecognizer:pan];

        [self updateWithLevel:0 animated:NO];
    }
    return self;
}

- (void)setupBeamLayers {
    // Soft radial halo behind torch head
    self.torchGlowLayer = [CALayer layer];
    CAGradientLayer *halo = [CAGradientLayer layer];
    halo.type = kCAGradientLayerRadial;
    halo.startPoint = CGPointMake(0.5, 0.5);
    halo.endPoint = CGPointMake(1.0, 1.0);
    halo.colors = @[
        (id)[UIColor colorWithRed:1.0 green:0.97 blue:0.92 alpha:0.55].CGColor,
        (id)[UIColor colorWithRed:1.0 green:0.90 blue:0.78 alpha:0.16].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor
    ];
    self.torchGlowLayer = halo;
    [self.layer addSublayer:self.torchGlowLayer];

    // Masked cone beam container
    self.beamContainer = [[UIView alloc] init];
    self.beamContainer.userInteractionEnabled = NO;
    self.beamContainer.backgroundColor = [UIColor clearColor];
    [self addSubview:self.beamContainer];

    self.beamMaskLayer = [CAShapeLayer layer];
    self.beamContainer.layer.mask = self.beamMaskLayer;

    // Chromatic horizontal prism gradient matching reference screenshot (amber left -> bright center -> cyan/blue right)
    self.prismGradient = [CAGradientLayer layer];
    self.prismGradient.startPoint = CGPointMake(0.0, 0.5);
    self.prismGradient.endPoint = CGPointMake(1.0, 0.5);
    [self.beamContainer.layer addSublayer:self.prismGradient];

    // Vertical fade mask applied onto prismGradient so the beam dissolves softly into the arc
    self.verticalFadeLayer = [CAGradientLayer layer];
    self.verticalFadeLayer.startPoint = CGPointMake(0.5, 1.0);
    self.verticalFadeLayer.endPoint = CGPointMake(0.5, 0.0);
    self.verticalFadeLayer.colors = @[
        (id)[UIColor colorWithWhite:1.0 alpha:0.95].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.58].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.20].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor
    ];
    self.verticalFadeLayer.locations = @[@0.0, @0.32, @0.72, @1.0];
    self.prismGradient.mask = self.verticalFadeLayer;

    [self applyBeamColors];
}

- (void)applyBeamColors {
    if (self.colorIndex == 1) {
        // Amber Orange
        self.prismGradient.colors = @[
            (id)[UIColor colorWithRed:1.00 green:0.42 blue:0.06 alpha:0.58].CGColor,
            (id)[UIColor colorWithRed:1.00 green:0.65 blue:0.22 alpha:0.62].CGColor,
            (id)[UIColor colorWithRed:1.00 green:0.84 blue:0.55 alpha:0.50].CGColor,
            (id)[UIColor colorWithRed:0.98 green:0.58 blue:0.18 alpha:0.48].CGColor
        ];
    } else if (self.colorIndex == 2) {
        // Soft Warm Gold
        self.prismGradient.colors = @[
            (id)[UIColor colorWithRed:0.96 green:0.68 blue:0.32 alpha:0.48].CGColor,
            (id)[UIColor colorWithRed:1.00 green:0.91 blue:0.70 alpha:0.60].CGColor,
            (id)[UIColor colorWithRed:1.00 green:0.95 blue:0.82 alpha:0.46].CGColor,
            (id)[UIColor colorWithRed:0.82 green:0.80 blue:0.65 alpha:0.38].CGColor
        ];
    } else {
        // Reference chromatic white (warm amber edge -> white center -> cyan/blue edge)
        self.prismGradient.colors = @[
            (id)[UIColor colorWithRed:0.95 green:0.52 blue:0.25 alpha:0.50].CGColor,
            (id)[UIColor colorWithRed:0.92 green:0.82 blue:0.68 alpha:0.34].CGColor,
            (id)[UIColor colorWithRed:0.96 green:0.97 blue:1.00 alpha:0.62].CGColor,
            (id)[UIColor colorWithRed:0.40 green:0.72 blue:0.96 alpha:0.44].CGColor,
            (id)[UIColor colorWithRed:0.36 green:0.46 blue:0.85 alpha:0.42].CGColor
        ];
    }
}

- (void)setupArcsAndControls {
    // Wide outer dotted arc
    self.dottedArcLayer = [CAShapeLayer layer];
    self.dottedArcLayer.fillColor = [UIColor clearColor].CGColor;
    self.dottedArcLayer.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.48].CGColor;
    self.dottedArcLayer.lineWidth = 2.1;
    self.dottedArcLayer.lineCap = kCALineCapRound;
    self.dottedArcLayer.lineDashPattern = @[@0.4, @6.2];
    [self.layer addSublayer:self.dottedArcLayer];

    // Inner thick glowing active brightness arc
    self.activeArcLayer = [CAShapeLayer layer];
    self.activeArcLayer.fillColor = [UIColor clearColor].CGColor;
    self.activeArcLayer.strokeColor = [UIColor whiteColor].CGColor;
    self.activeArcLayer.lineWidth = 3.2;
    self.activeArcLayer.lineCap = kCALineCapRound;
    [self.layer addSublayer:self.activeArcLayer];

    // Top-right Power button circle
    self.powerButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.powerButton.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.15];
    self.powerButton.tintColor = [UIColor whiteColor];
    self.powerButton.layer.cornerRadius = 18.0;
    UIImageSymbolConfiguration *pCfg = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold];
    [self.powerButton setImage:[UIImage systemImageNamed:@"power" withConfiguration:pCfg] forState:UIControlStateNormal];
    [self.powerButton addTarget:self action:@selector(handlePowerTap) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:self.powerButton];

    // Sun brightness icon below power button
    UIImageSymbolConfiguration *sCfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightRegular];
    self.sunIconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"sun.max" withConfiguration:sCfg]];
    self.sunIconView.tintColor = [UIColor colorWithWhite:1.0 alpha:0.82];
    self.sunIconView.contentMode = UIViewContentModeScaleAspectFit;
    [self addSubview:self.sunIconView];

    // Center-bottom glowing torch button
    self.torchButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *tCfg = [UIImageSymbolConfiguration configurationWithPointSize:40 weight:UIImageSymbolWeightMedium];
    [self.torchButton setImage:[UIImage systemImageNamed:@"flashlight.on.fill" withConfiguration:tCfg] forState:UIControlStateNormal];
    self.torchButton.tintColor = [UIColor whiteColor];
    [self.torchButton addTarget:self action:@selector(handlePowerTap) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:self.torchButton];
}

- (void)setupColorSwatches {
    NSArray<UIColor *> *swatchColors = @[
        [UIColor colorWithRed:0.99 green:0.97 blue:0.93 alpha:1.0], // Warm White
        [UIColor colorWithRed:1.00 green:0.59 blue:0.13 alpha:1.0], // Amber Orange
        [UIColor colorWithRed:1.00 green:0.85 blue:0.58 alpha:1.0], // Soft Gold
    ];

    NSMutableArray<UIButton *> *arr = [NSMutableArray arrayWithCapacity:3];
    for (NSUInteger i = 0; i < swatchColors.count; i++) {
        UIButton *sw = [UIButton buttonWithType:UIButtonTypeCustom];
        sw.backgroundColor = swatchColors[i];
        sw.tag = (NSInteger)i;
        sw.layer.cornerRadius = 14.0;
        sw.clipsToBounds = YES;
        sw.tintColor = [UIColor colorWithWhite:0.14 alpha:1.0];
        [sw addTarget:self action:@selector(handleSwatchTap:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:sw];
        [arr addObject:sw];
    }
    self.colorSwatches = [arr copy];
    [self refreshSwatchCheckmarks];
}

- (void)refreshSwatchCheckmarks {
    UIImageSymbolConfiguration *cCfg = [UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightBold];
    UIImage *check = [UIImage systemImageNamed:@"checkmark" withConfiguration:cCfg];
    for (NSUInteger i = 0; i < self.colorSwatches.count; i++) {
        UIButton *sw = self.colorSwatches[i];
        [sw setImage:((NSInteger)i == self.colorIndex) ? check : nil forState:UIControlStateNormal];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat h = CGRectGetHeight(self.bounds);
    if (w <= 0 || h <= 0) return;

    CGFloat cx = w * 0.5;
    CGFloat torchCenterY = h - 38.0;
    CGFloat torchSize = 54.0;

    // Power button & sun icon on top-right
    self.powerButton.frame = CGRectMake(w - 50.0, 26.0, 36.0, 36.0);
    self.sunIconView.frame = CGRectMake(w - 41.0, 92.0, 18.0, 18.0);

    // Torch centered at bottom
    self.torchButton.frame = CGRectMake(cx - torchSize * 0.5, torchCenterY - torchSize * 0.5, torchSize, torchSize);

    // Soft radial halo behind torch
    CGFloat haloSize = 112.0;
    self.torchGlowLayer.frame = CGRectMake(cx - haloSize * 0.5, torchCenterY - haloSize * 0.5 - 6.0, haloSize, haloSize);

    // 3 color swatches at bottom-right
    CGFloat swSize = 28.0;
    CGFloat swGap = 11.0;
    CGFloat swY = h - 42.0;
    CGFloat totalSwW = swSize * 3 + swGap * 2;
    CGFloat startSwX = w - totalSwW - 18.0;
    for (NSUInteger i = 0; i < self.colorSwatches.count; i++) {
        self.colorSwatches[i].frame = CGRectMake(startSwX + i * (swSize + swGap), swY, swSize, swSize);
        self.colorSwatches[i].layer.cornerRadius = swSize * 0.5;
    }

    // Arcs centered below torch so they arch smoothly over the top of the panel
    CGFloat frac = (self.level > 0) ? (CGFloat)self.level / 4.0 : 0.25;
    CGFloat outerRadius = MIN(w * 0.48, 178.0);
    CGPoint arcCenter = CGPointMake(cx, 18.0 + outerRadius);

    // Outer dotted arc (wide sweep)
    CGFloat outerSpan = 1.06;
    UIBezierPath *dotted = [UIBezierPath bezierPathWithArcCenter:arcCenter
                                                          radius:outerRadius
                                                      startAngle:-M_PI_2 - outerSpan
                                                        endAngle:-M_PI_2 + outerSpan
                                                       clockwise:YES];
    self.dottedArcLayer.path = dotted.CGPath;

    // Inner thick white active arc (sweep scales smoothly with brightness 1..4)
    CGFloat innerRadius = outerRadius - 9.0;
    CGFloat innerSpan = 0.28 + 0.66 * frac;
    UIBezierPath *active = [UIBezierPath bezierPathWithArcCenter:arcCenter
                                                          radius:innerRadius
                                                      startAngle:-M_PI_2 - innerSpan
                                                        endAngle:-M_PI_2 + innerSpan
                                                       clockwise:YES];
    self.activeArcLayer.path = active.CGPath;

    // Chromatic beam cone expanding from torch head up to the active arc
    CGFloat beamTopY = 26.0;
    CGFloat beamBottomY = torchCenterY - 18.0;
    CGFloat beamH = MAX(30.0, beamBottomY - beamTopY);
    CGFloat beamTopHalfW = MIN(w * 0.42, 62.0 + 78.0 * frac);
    CGFloat beamBotHalfW = 14.0;

    self.beamContainer.frame = CGRectMake(0, beamTopY, w, beamH + 4.0);
    self.prismGradient.frame = self.beamContainer.bounds;
    self.verticalFadeLayer.frame = self.prismGradient.bounds;

    UIBezierPath *cone = [UIBezierPath bezierPath];
    [cone moveToPoint:CGPointMake(cx - beamBotHalfW, beamH)];
    [cone addLineToPoint:CGPointMake(cx - beamTopHalfW, 18.0)];
    [cone addQuadCurveToPoint:CGPointMake(cx + beamTopHalfW, 18.0) controlPoint:CGPointMake(cx, -10.0)];
    [cone addLineToPoint:CGPointMake(cx + beamBotHalfW, beamH)];
    [cone closePath];
    self.beamMaskLayer.path = cone.CGPath;
}

- (void)updateWithLevel:(NSUInteger)level animated:(BOOL)animated {
    self.level = MIN(4, level);
    BOOL isOn = (self.level > 0);
    CGFloat frac = (CGFloat)self.level / 4.0;

    UIImageSymbolConfiguration *tCfg = [UIImageSymbolConfiguration configurationWithPointSize:40 weight:UIImageSymbolWeightMedium];
    [self.torchButton setImage:[UIImage systemImageNamed:(isOn ? @"flashlight.on.fill" : @"flashlight.off.fill") withConfiguration:tCfg]
                      forState:UIControlStateNormal];

    void (^apply)(void) = ^{
        self.beamContainer.alpha = isOn ? (0.35 + 0.65 * frac) : 0.0;
        self.torchGlowLayer.opacity = isOn ? (float)(0.25 + 0.75 * frac) : 0.0f;
        self.activeArcLayer.opacity = isOn ? 1.0f : 0.22f;
        self.powerButton.backgroundColor = isOn ? [UIColor colorWithWhite:1.0 alpha:0.20] : [UIColor colorWithWhite:1.0 alpha:0.10];
        self.torchButton.tintColor = isOn ? [UIColor whiteColor] : [UIColor colorWithWhite:0.42 alpha:1.0];
        self.sunIconView.alpha = isOn ? (0.55 + 0.45 * frac) : 0.30;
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

- (void)handleSwatchTap:(UIButton *)sender {
    self.colorIndex = sender.tag;
    [self applyBeamColors];
    [self refreshSwatchCheckmarks];
    UISelectionFeedbackGenerator *gen = [[UISelectionFeedbackGenerator alloc] init];
    [gen selectionChanged];
}

- (void)handlePowerTap {
    if ([self.delegate respondsToSelector:@selector(flashlightViewDidTogglePower)]) {
        [self.delegate flashlightViewDidTogglePower];
    }
}

- (void)handlePan:(UIPanGestureRecognizer *)gr {
    CGPoint loc = [gr locationInView:self];
    CGFloat w = MAX(1.0, CGRectGetWidth(self.bounds));
    CGFloat h = MAX(1.0, CGRectGetHeight(self.bounds));

    // Ignore pans starting directly on color swatches
    if (loc.y > h - 55.0 && loc.x > w - 135.0) return;

    // Smooth vertical brightness drag (top = 4, bottom = 1)
    CGFloat normY = 1.0 - MAX(0.0, MIN(1.0, (loc.y - 20.0) / (h - 75.0)));
    NSUInteger newLevel = (NSUInteger)MAX(1, MIN(4, llround(normY * 4.0)));
    if (newLevel != self.level) {
        [self updateWithLevel:newLevel animated:YES];
        if ([self.delegate respondsToSelector:@selector(flashlightViewDidChangeLevel:)]) {
            [self.delegate flashlightViewDidChangeLevel:newLevel];
        }
    }
}

@end
