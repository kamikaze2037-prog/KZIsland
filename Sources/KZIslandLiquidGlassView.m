#import "KZIslandLiquidGlassView.h"
#import <dlfcn.h>
#import <objc/message.h>

static id KZCreateCAFilter(NSString *type) {
    Class cls = NSClassFromString(@"CAFilter");
    if (!cls) return nil;
    @try {
        SEL selWithType = NSSelectorFromString(@"filterWithType:");
        if ([cls respondsToSelector:selWithType]) {
            return ((id (*)(id, SEL, NSString *))objc_msgSend)(cls, selWithType, type);
        }
        SEL selWithName = NSSelectorFromString(@"filterWithName:");
        if ([cls respondsToSelector:selWithName]) {
            return ((id (*)(id, SEL, NSString *))objc_msgSend)(cls, selWithName, type);
        }
    } @catch (__unused NSException *e) {}
    return nil;
}

static NSString *KZAvailableLiquidAssFilterType(BOOL compactBubble) {
    static BOOL probed = NO;
    static BOOL hasLiquidAssRuntime = NO;
    if (!probed) {
        probed = YES;
        hasLiquidAssRuntime = (NSClassFromString(@"LGLiquidGlassView") != nil)
                           || (NSClassFromString(@"LGLiveBackdropView") != nil)
                           || (dlsym(RTLD_DEFAULT, "LGLiquidGlassViewCreate") != nil);
    }
    if (!hasLiquidAssRuntime) return nil;

    // Prefer crystal-clear #00000000 presets (matches Home Screen Dock/Folders; avoids pillhud's #00000066 dark tint!)
    NSArray<NSString *> *candidates = compactBubble
        ? @[@"dylv.liquidglass.quickaction", @"dylv.liquidglass.searchpill", @"dylv.liquidglass.notification", @"dylv.liquidglass.refraction"]
        : @[@"dylv.liquidglass.searchpill", @"dylv.liquidglass.notification", @"dylv.liquidglass.openfolder", @"dylv.liquidglass.dock", @"dylv.liquidglass.refraction"];
    for (NSString *type in candidates) {
        id f = KZCreateCAFilter(type);
        if (f) {
            @try {
                NSString *actual = [f valueForKey:@"type"];
                if ([actual isEqualToString:type]) return type;
            } @catch (__unused NSException *e) {}
        }
    }
    return nil;
}

static NSArray *KZBuildGlassFilters(CGFloat blurRadius, CGFloat saturation, CGFloat contrast, CGFloat brightness) {
    NSMutableArray *filters = [NSMutableArray array];

    id blur = KZCreateCAFilter(@"gaussianBlur");
    if (blur) {
        @try {
            [blur setValue:@(blurRadius) forKey:@"inputRadius"];
            [blur setValue:@YES forKey:@"inputNormalizeEdges"];
            [filters addObject:blur];
        } @catch (__unused NSException *e) {}
    }

    if (fabs(saturation - 1.0) > 0.01) {
        id sat = KZCreateCAFilter(@"colorSaturate");
        if (sat) {
            @try {
                [sat setValue:@(saturation) forKey:@"inputAmount"];
                [filters addObject:sat];
            } @catch (__unused NSException *e) {}
        }
    }

    if (fabs(contrast - 1.0) > 0.01) {
        id con = KZCreateCAFilter(@"colorContrast");
        if (con) {
            @try {
                [con setValue:@(contrast) forKey:@"inputAmount"];
                [filters addObject:con];
            } @catch (__unused NSException *e) {}
        }
    }

    if (fabs(brightness) > 0.005) {
        id bri = KZCreateCAFilter(@"colorBrightness");
        if (bri) {
            @try {
                [bri setValue:@(brightness) forKey:@"inputAmount"];
                [filters addObject:bri];
            } @catch (__unused NSException *e) {}
        }
    }

    return [filters copy];
}

// Lightweight UIView backed directly by QuartzCore's private CABackdropLayer on iOS 15+.
@interface KZBackdropLayerHostView : UIView
@property (nonatomic, assign, readonly) BOOL isTrueBackdrop;
- (void)configureWithScale:(CGFloat)scale filters:(NSArray *)filters liquidAssMode:(BOOL)liquidAssMode;
@end

@implementation KZBackdropLayerHostView {
    BOOL _configured;
    BOOL _isTrueBackdrop;
    BOOL _appliedLiquidAssMode;
    CGFloat _appliedScale;
    NSString *_uniqueGroupName;
}

+ (Class)layerClass {
    return NSClassFromString(@"CABackdropLayer") ?: [CALayer class];
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor clearColor];
        Class bd = NSClassFromString(@"CABackdropLayer");
        _isTrueBackdrop = (bd && [self.layer isKindOfClass:bd]);
        _uniqueGroupName = [[NSUUID UUID] UUIDString];
    }
    return self;
}

- (void)configureWithScale:(CGFloat)scale filters:(NSArray *)filters liquidAssMode:(BOOL)liquidAssMode {
    if (!_isTrueBackdrop) return;
    @try {
        if (!_configured || _appliedLiquidAssMode != liquidAssMode || fabs(_appliedScale - scale) > 0.01) {
            [self.layer setValue:@NO forKey:@"layerUsesCoreImageFilters"];
            if (liquidAssMode) {
                // Exact flags required by LiquidAssBackboardd Metal render-server shader
                [self.layer setValue:@NO forKey:@"windowServerAware"];
                [self.layer setValue:_uniqueGroupName forKey:@"groupName"];
                [self.layer setValue:@"dylv.liquidglass" forKey:@"groupNamespace"];
                [self.layer setValue:@YES forKey:@"ignoresScreenClip"];
            } else {
                [self.layer setValue:@YES forKey:@"windowServerAware"];
                [self.layer setValue:_uniqueGroupName forKey:@"groupName"];
            }
            [self.layer setValue:@(scale) forKey:@"scale"];
            _configured = YES;
            _appliedLiquidAssMode = liquidAssMode;
            _appliedScale = scale;
        }
        // Re-assign array so Core Animation always applies updated filter parameters
        self.layer.filters = filters;
    } @catch (__unused NSException *e) {}
}

@end

@interface KZIslandLiquidGlassView ()

@property (nonatomic, assign) KZGlassPreset preset;
@property (nonatomic, strong) UIColor *accentColor;
@property (nonatomic, assign) BOOL usingLiquidAssShader;

// Real optical CABackdropLayer stack (auto-upgrades to LiquidAssBackboardd Metal shader when installed!)
@property (nonatomic, strong) KZBackdropLayerHostView *coreBackdropView;
@property (nonatomic, strong) UIView *edgeLensContainerView;
@property (nonatomic, strong) KZBackdropLayerHostView *edgeLensBackdropView;
@property (nonatomic, strong) CAShapeLayer *edgeLensMaskLayer;
@property (nonatomic, strong) UIVisualEffectView *fallbackBlurView;

// Sheer glass tint + optical reflections + prismatic iOS 26 rim light
@property (nonatomic, strong) UIView *tintView;
@property (nonatomic, strong) CAGradientLayer *bodyDepthGradient;
@property (nonatomic, strong) CAGradientLayer *topSheenLayer;
@property (nonatomic, strong) CAGradientLayer *bottomBounceLayer;
@property (nonatomic, strong) CAShapeLayer *innerCausticLayer;
@property (nonatomic, strong) CAGradientLayer *outerRimGradientLayer;
@property (nonatomic, strong) CAShapeLayer *outerRimMaskLayer;

@end

@implementation KZIslandLiquidGlassView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.clipsToBounds = YES;
        self.layer.masksToBounds = YES;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        _accentColor = [UIColor colorWithRed:0.35 green:0.78 blue:1.0 alpha:1.0];
        _preset = KZGlassPresetDarkLiquid;

        [self buildLayers];
        [self applyPreset:KZGlassPresetDarkLiquid accentColor:_accentColor];
    }
    return self;
}

- (void)buildLayers {
    BOOL hasBackdrop = (NSClassFromString(@"CABackdropLayer") != nil && NSClassFromString(@"CAFilter") != nil);

    if (hasBackdrop) {
        // 1) Core backdrop (auto-uses LiquidAssBackboardd Metal refraction shader if installed!)
        self.coreBackdropView = [[KZBackdropLayerHostView alloc] init];
        [self addSubview:self.coreBackdropView];

        // 2) Standalone optical curved-bezel edge lensing ring (used when LiquidAss is not installed)
        self.edgeLensContainerView = [[UIView alloc] init];
        self.edgeLensContainerView.userInteractionEnabled = NO;
        self.edgeLensContainerView.backgroundColor = [UIColor clearColor];
        self.edgeLensMaskLayer = [CAShapeLayer layer];
        self.edgeLensMaskLayer.fillRule = kCAFillRuleEvenOdd;
        self.edgeLensMaskLayer.fillColor = [UIColor whiteColor].CGColor;
        self.edgeLensContainerView.layer.mask = self.edgeLensMaskLayer;
        [self addSubview:self.edgeLensContainerView];

        self.edgeLensBackdropView = [[KZBackdropLayerHostView alloc] init];
        [self.edgeLensContainerView addSubview:self.edgeLensBackdropView];
    } else {
        UIBlurEffect *fx = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
        self.fallbackBlurView = [[UIVisualEffectView alloc] initWithEffect:fx];
        self.fallbackBlurView.userInteractionEnabled = NO;
        [self addSubview:self.fallbackBlurView];
    }

    // 3) Subtle tinted glass body
    self.tintView = [[UIView alloc] init];
    self.tintView.userInteractionEnabled = NO;
    [self addSubview:self.tintView];

    self.bodyDepthGradient = [CAGradientLayer layer];
    self.bodyDepthGradient.startPoint = CGPointMake(0.5, 0.0);
    self.bodyDepthGradient.endPoint = CGPointMake(0.5, 1.0);
    [self.layer addSublayer:self.bodyDepthGradient];

    // 4) Top optical meniscus catchlight (convex glass reflection)
    self.topSheenLayer = [CAGradientLayer layer];
    self.topSheenLayer.startPoint = CGPointMake(0.18, 0.0);
    self.topSheenLayer.endPoint = CGPointMake(0.62, 1.0);
    [self.layer addSublayer:self.topSheenLayer];

    // 5) Bottom internal caustic bounce
    self.bottomBounceLayer = [CAGradientLayer layer];
    self.bottomBounceLayer.startPoint = CGPointMake(0.5, 0.55);
    self.bottomBounceLayer.endPoint = CGPointMake(0.82, 1.0);
    [self.layer addSublayer:self.bottomBounceLayer];

    // 6) Inner caustic hairline inset (3D glass rim thickness)
    self.innerCausticLayer = [CAShapeLayer layer];
    self.innerCausticLayer.fillColor = [UIColor clearColor].CGColor;
    self.innerCausticLayer.lineWidth = 0.7;
    [self.layer addSublayer:self.innerCausticLayer];

    // 7) Outer directional prismatic iOS 26 specular rim
    self.outerRimGradientLayer = [CAGradientLayer layer];
    self.outerRimGradientLayer.startPoint = CGPointMake(0.0, 0.0);
    self.outerRimGradientLayer.endPoint = CGPointMake(1.0, 1.0);
    self.outerRimMaskLayer = [CAShapeLayer layer];
    self.outerRimMaskLayer.fillColor = [UIColor clearColor].CGColor;
    self.outerRimMaskLayer.strokeColor = [UIColor whiteColor].CGColor;
    self.outerRimMaskLayer.lineWidth = 1.35;
    self.outerRimGradientLayer.mask = self.outerRimMaskLayer;
    [self.layer addSublayer:self.outerRimGradientLayer];
}

- (void)setCornerRadius:(CGFloat)cornerRadius {
    _cornerRadius = cornerRadius;
    self.layer.cornerRadius = cornerRadius;
}

- (void)applyPreset:(KZGlassPreset)preset accentColor:(UIColor *)accentColor {
    _preset = preset;
    if (accentColor) _accentColor = accentColor;

    BOOL hidden = (preset == KZGlassPresetHidden);
    self.hidden = hidden;
    if (hidden) return;

    // Tier 1: Auto-integrate with LiquidAssBackboardd's real Metal refraction shader if installed!
    NSString *laFilterType = (self.coreBackdropView.isTrueBackdrop) ? KZAvailableLiquidAssFilterType(self.compactBubble) : nil;
    id laFilter = laFilterType ? KZCreateCAFilter(laFilterType) : nil;
    if (laFilter) {
        self.usingLiquidAssShader = YES;
        // LiquidAssBackboardd renders its own curved refraction, dispersion & specular rim — keep overlays minimal!
        [self.coreBackdropView configureWithScale:1.0 filters:@[laFilter] liquidAssMode:YES];
        self.edgeLensContainerView.hidden = YES;
        self.bodyDepthGradient.hidden = YES;
        self.topSheenLayer.hidden = YES;
        self.bottomBounceLayer.hidden = YES;
        self.innerCausticLayer.hidden = YES;
        self.outerRimGradientLayer.hidden = (preset != KZGlassPresetNeon);

        switch (preset) {
            case KZGlassPresetDarkLiquid:
                self.tintView.backgroundColor = [UIColor clearColor];
                break;
            case KZGlassPresetLightLiquid:
                self.tintView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
                break;
            case KZGlassPresetTitanium:
                self.tintView.backgroundColor = [UIColor colorWithRed:0.10 green:0.12 blue:0.15 alpha:0.16];
                break;
            case KZGlassPresetNeon:
                self.tintView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.04];
                self.outerRimMaskLayer.lineWidth = self.compactBubble ? 1.2 : 1.7;
                self.outerRimGradientLayer.colors = @[
                    (id)[_accentColor colorWithAlphaComponent:0.95].CGColor,
                    (id)[UIColor colorWithWhite:1.0 alpha:0.40].CGColor,
                    (id)[_accentColor colorWithAlphaComponent:0.42].CGColor,
                    (id)[_accentColor colorWithAlphaComponent:0.92].CGColor
                ];
                self.outerRimGradientLayer.locations = @[@0.0, @0.35, @0.65, @1.0];
                break;
            case KZGlassPresetMinimal:
            default:
                self.tintView.backgroundColor = [UIColor clearColor];
                break;
        }
        [self setNeedsLayout];
        return;
    }

    // Tier 2: Standalone crystal-clear CABackdropLayer + CAFilter + curved bezel magnification fallback
    self.usingLiquidAssShader = NO;

    CGFloat coreBlur = 2.6, coreSat = 1.90, coreContrast = 1.03, coreBri = 0.02;
    CGFloat lensBlur = 1.0, lensSat = 2.25, lensBri = 0.08;
    BOOL useEdgeLens = NO;

    self.topSheenLayer.hidden = YES;
    self.bottomBounceLayer.hidden = YES;
    self.bodyDepthGradient.hidden = YES;
    self.innerCausticLayer.hidden = YES;
    self.outerRimGradientLayer.hidden = YES;

    switch (preset) {
        case KZGlassPresetDarkLiquid:
            coreBlur = 2.6; coreSat = 1.90; coreContrast = 1.03; coreBri = 0.02;
            lensBlur = 0.9; lensSat = 2.25; lensBri = 0.08;
            useEdgeLens = YES;
            self.tintView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.03];
            self.bodyDepthGradient.hidden = NO;
            self.bodyDepthGradient.colors = @[
                (id)[UIColor colorWithWhite:1.0 alpha:0.10].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.03].CGColor
            ];
            self.bodyDepthGradient.locations = @[@0.0, @0.48, @1.0];

            self.topSheenLayer.hidden = NO;
            self.topSheenLayer.colors = @[
                (id)[UIColor colorWithWhite:1.0 alpha:0.28].CGColor,
                (id)[UIColor colorWithRed:0.84 green:0.94 blue:1.0 alpha:0.08].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor
            ];
            self.topSheenLayer.locations = @[@0.0, @0.24, @0.58];

            self.bottomBounceLayer.hidden = NO;
            self.bottomBounceLayer.colors = @[
                (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
                (id)[UIColor colorWithRed:0.88 green:0.94 blue:1.0 alpha:0.15].CGColor
            ];

            self.innerCausticLayer.hidden = NO;
            self.innerCausticLayer.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;

            self.outerRimGradientLayer.hidden = NO;
            self.outerRimMaskLayer.lineWidth = self.compactBubble ? 1.15 : 1.4;
            self.outerRimGradientLayer.colors = @[
                (id)[UIColor colorWithWhite:1.0 alpha:0.96].CGColor,
                (id)[UIColor colorWithRed:0.74 green:0.92 blue:1.0 alpha:0.52].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.08].CGColor,
                (id)[UIColor colorWithRed:0.88 green:0.86 blue:1.0 alpha:0.26].CGColor,
                (id)[UIColor colorWithRed:0.94 green:0.98 blue:1.0 alpha:0.72].CGColor
            ];
            self.outerRimGradientLayer.locations = @[@0.0, @0.20, @0.50, @0.78, @1.0];
            if (self.fallbackBlurView) {
                self.fallbackBlurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial];
            }
            break;

        case KZGlassPresetLightLiquid:
            coreBlur = 4.2; coreSat = 1.95; coreContrast = 1.04; coreBri = 0.12;
            lensBlur = 1.1; lensSat = 2.30; lensBri = 0.18;
            useEdgeLens = YES;
            self.tintView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
            self.bodyDepthGradient.hidden = NO;
            self.bodyDepthGradient.colors = @[
                (id)[UIColor colorWithWhite:1.0 alpha:0.22].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.02].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.12].CGColor
            ];
            self.bodyDepthGradient.locations = @[@0.0, @0.46, @1.0];

            self.topSheenLayer.hidden = NO;
            self.topSheenLayer.colors = @[
                (id)[UIColor colorWithWhite:1.0 alpha:0.46].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.10].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor
            ];
            self.topSheenLayer.locations = @[@0.0, @0.28, @0.62];

            self.bottomBounceLayer.hidden = NO;
            self.bottomBounceLayer.colors = @[
                (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.24].CGColor
            ];

            self.innerCausticLayer.hidden = NO;
            self.innerCausticLayer.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.38].CGColor;

            self.outerRimGradientLayer.hidden = NO;
            self.outerRimMaskLayer.lineWidth = self.compactBubble ? 1.2 : 1.5;
            self.outerRimGradientLayer.colors = @[
                (id)[UIColor colorWithWhite:1.0 alpha:1.0].CGColor,
                (id)[UIColor colorWithRed:0.84 green:0.96 blue:1.0 alpha:0.65].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.15].CGColor,
                (id)[UIColor colorWithRed:0.94 green:0.88 blue:1.0 alpha:0.44].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.92].CGColor
            ];
            self.outerRimGradientLayer.locations = @[@0.0, @0.22, @0.50, @0.78, @1.0];
            if (self.fallbackBlurView) {
                self.fallbackBlurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialLight];
            }
            break;

        case KZGlassPresetTitanium:
            coreBlur = 7.0; coreSat = 1.40; coreContrast = 1.06; coreBri = -0.02;
            lensBlur = 1.6; lensSat = 1.65; lensBri = 0.05;
            useEdgeLens = YES;
            self.tintView.backgroundColor = [UIColor colorWithRed:0.09 green:0.10 blue:0.13 alpha:0.18];
            self.topSheenLayer.hidden = NO;
            self.topSheenLayer.colors = @[
                (id)[UIColor colorWithRed:0.90 green:0.93 blue:0.97 alpha:0.22].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor
            ];
            self.outerRimGradientLayer.hidden = NO;
            self.outerRimMaskLayer.lineWidth = self.compactBubble ? 1.15 : 1.45;
            self.outerRimGradientLayer.colors = @[
                (id)[UIColor colorWithRed:0.92 green:0.95 blue:0.98 alpha:0.88].CGColor,
                (id)[UIColor colorWithRed:0.46 green:0.50 blue:0.56 alpha:0.34].CGColor,
                (id)[UIColor colorWithRed:0.24 green:0.26 blue:0.30 alpha:0.18].CGColor,
                (id)[UIColor colorWithRed:0.80 green:0.84 blue:0.90 alpha:0.74].CGColor
            ];
            self.outerRimGradientLayer.locations = @[@0.0, @0.32, @0.62, @1.0];
            if (self.fallbackBlurView) {
                self.fallbackBlurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark];
            }
            break;

        case KZGlassPresetNeon: {
            coreBlur = 3.6; coreSat = 1.88; coreContrast = 1.04; coreBri = 0.0;
            lensBlur = 1.1; lensSat = 2.25; lensBri = 0.07;
            useEdgeLens = YES;
            self.tintView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.06];
            self.topSheenLayer.hidden = NO;
            self.topSheenLayer.colors = @[
                (id)[UIColor colorWithWhite:1.0 alpha:0.20].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor
            ];
            self.bottomBounceLayer.hidden = NO;
            self.bottomBounceLayer.colors = @[
                (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
                (id)[_accentColor colorWithAlphaComponent:0.18].CGColor
            ];
            self.outerRimGradientLayer.hidden = NO;
            self.outerRimMaskLayer.lineWidth = self.compactBubble ? 1.25 : 1.7;
            self.outerRimGradientLayer.colors = @[
                (id)[_accentColor colorWithAlphaComponent:0.96].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.42].CGColor,
                (id)[_accentColor colorWithAlphaComponent:0.42].CGColor,
                (id)[_accentColor colorWithAlphaComponent:0.94].CGColor
            ];
            self.outerRimGradientLayer.locations = @[@0.0, @0.35, @0.65, @1.0];
            if (self.fallbackBlurView) {
                self.fallbackBlurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial];
            }
            break;
        }

        case KZGlassPresetMinimal:
            coreBlur = 2.2; coreSat = 1.65; coreContrast = 1.02; coreBri = 0.01;
            useEdgeLens = NO;
            self.tintView.backgroundColor = [UIColor clearColor];
            if (self.fallbackBlurView) {
                self.fallbackBlurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial];
            }
            break;

        default:
            break;
    }

    if (self.coreBackdropView) {
        NSArray *coreFilters = KZBuildGlassFilters(coreBlur, coreSat, coreContrast, coreBri);
        [self.coreBackdropView configureWithScale:0.5 filters:coreFilters liquidAssMode:NO];
    }
    if (self.edgeLensContainerView && self.edgeLensBackdropView) {
        self.edgeLensContainerView.hidden = !useEdgeLens;
        if (useEdgeLens) {
            NSArray *lensFilters = KZBuildGlassFilters(lensBlur, lensSat, 1.06, lensBri);
            [self.edgeLensBackdropView configureWithScale:1.0 filters:lensFilters liquidAssMode:NO];
        }
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    CGFloat w = CGRectGetWidth(bounds);
    CGFloat h = CGRectGetHeight(bounds);
    if (w < 1.0 || h < 1.0) return;

    self.coreBackdropView.frame = bounds;
    self.fallbackBlurView.frame = bounds;
    self.tintView.frame = bounds;

    CGFloat cr = MIN(self.cornerRadius, h * 0.5);
    self.layer.cornerRadius = cr;
    if (self.usingLiquidAssShader) {
        // LiquidAssBackboardd reads cornerRadius & cornerCurve directly from the CABackdropLayer!
        self.coreBackdropView.layer.cornerRadius = cr;
        self.coreBackdropView.layer.cornerCurve = kCACornerCurveContinuous;
        self.coreBackdropView.layer.masksToBounds = YES;
    }

    self.edgeLensContainerView.frame = bounds;
    // Physically magnify behind-rim pixels outward across the curved outer bezel!
    if (!self.edgeLensContainerView.hidden && self.edgeLensBackdropView) {
        CGFloat sx = MIN(1.11, MAX(1.03, (w + 9.0) / w));
        CGFloat sy = MIN(1.15, MAX(1.045, (h + 9.0) / h));
        self.edgeLensBackdropView.bounds = bounds;
        self.edgeLensBackdropView.center = CGPointMake(w * 0.5, h * 0.5);
        self.edgeLensBackdropView.transform = CGAffineTransformMakeScale(sx, sy);
    }

    CGFloat bezelW = self.compactBubble ? 4.5 : ((h > 50.0) ? 8.5 : 5.5);
    UIBezierPath *ringPath = [UIBezierPath bezierPathWithRoundedRect:bounds cornerRadius:cr];
    CGRect innerCut = CGRectInset(bounds, bezelW, bezelW);
    if (CGRectGetWidth(innerCut) > 2.0 && CGRectGetHeight(innerCut) > 2.0) {
        [ringPath appendPath:[UIBezierPath bezierPathWithRoundedRect:innerCut cornerRadius:MAX(0, cr - bezelW)]];
    }

    UIBezierPath *outerRim = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(bounds, 0.65, 0.65)
                                                        cornerRadius:MAX(0, cr - 0.65)];
    UIBezierPath *innerCaustic = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(bounds, 2.0, 2.0)
                                                            cornerRadius:MAX(0, cr - 2.0)];

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.edgeLensMaskLayer.frame = bounds;
    self.edgeLensMaskLayer.path = ringPath.CGPath;
    self.bodyDepthGradient.frame = bounds;
    self.topSheenLayer.frame = bounds;
    self.bottomBounceLayer.frame = bounds;
    self.innerCausticLayer.frame = bounds;
    self.innerCausticLayer.path = innerCaustic.CGPath;
    self.outerRimGradientLayer.frame = bounds;
    self.outerRimMaskLayer.frame = bounds;
    self.outerRimMaskLayer.path = outerRim.CGPath;
    [CATransaction commit];
}

- (void)syncWithContainerAnimation:(CAAnimation *)boundsAnim {
    if (![boundsAnim isKindOfClass:[CABasicAnimation class]]) return;
    CGRect bounds = self.bounds;
    CGFloat w = CGRectGetWidth(bounds);
    CGFloat h = CGRectGetHeight(bounds);
    if (w < 1.0 || h < 1.0) return;

    CGPoint center = CGPointMake(w * 0.5, h * 0.5);
    NSArray<CALayer *> *layers = @[
        self.bodyDepthGradient, self.topSheenLayer, self.bottomBounceLayer,
        self.innerCausticLayer, self.outerRimGradientLayer, self.outerRimMaskLayer,
        self.edgeLensMaskLayer
    ];
    for (CALayer *gl in layers) {
        CABasicAnimation *bAnim = (CABasicAnimation *)[boundsAnim copy];
        bAnim.keyPath = @"bounds";
        bAnim.fromValue = [NSValue valueWithCGRect:gl.bounds];
        bAnim.toValue = [NSValue valueWithCGRect:bounds];
        [gl addAnimation:bAnim forKey:@"bounds"];

        CABasicAnimation *pAnim = (CABasicAnimation *)[boundsAnim copy];
        pAnim.keyPath = @"position";
        pAnim.fromValue = [NSValue valueWithCGPoint:gl.position];
        pAnim.toValue = [NSValue valueWithCGPoint:center];
        [gl addAnimation:pAnim forKey:@"position"];
    }

    CGFloat cr = MIN(self.cornerRadius, h * 0.5);
    UIBezierPath *outerRim = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(bounds, 0.65, 0.65)
                                                        cornerRadius:MAX(0, cr - 0.65)];
    if (self.outerRimMaskLayer.path) {
        CABasicAnimation *a = (CABasicAnimation *)[boundsAnim copy];
        a.keyPath = @"path";
        a.fromValue = (__bridge id)self.outerRimMaskLayer.path;
        a.toValue = (__bridge id)outerRim.CGPath;
        [self.outerRimMaskLayer addAnimation:a forKey:@"path"];
    }

    UIBezierPath *innerCaustic = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(bounds, 2.0, 2.0)
                                                            cornerRadius:MAX(0, cr - 2.0)];
    if (self.innerCausticLayer.path) {
        CABasicAnimation *a = (CABasicAnimation *)[boundsAnim copy];
        a.keyPath = @"path";
        a.fromValue = (__bridge id)self.innerCausticLayer.path;
        a.toValue = (__bridge id)innerCaustic.CGPath;
        [self.innerCausticLayer addAnimation:a forKey:@"path"];
    }
}

@end
