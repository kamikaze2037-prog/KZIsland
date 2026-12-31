#import "KZIslandPillView.h"
#import "KZIslandPrefs.h"
#import "KZIslandAudioVisualizer.h"
#import "KZIslandFlashlightView.h"
#import "KZIslandProgressBar.h"

static UIFont *KZRoundedClockFont(CGFloat size, UIFontWeight weight) {
    UIFont *base = [UIFont systemFontOfSize:size weight:weight];
    UIFontDescriptor *desc = [base.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    if (!desc) {
        return [UIFont monospacedDigitSystemFontOfSize:size weight:weight];
    }
    NSDictionary *feature = @{
        UIFontFeatureTypeIdentifierKey: @(6),      // kNumberSpacingType
        UIFontFeatureSelectorIdentifierKey: @(0),  // kMonospacedNumbersSelector
    };
    desc = [desc fontDescriptorByAddingAttributes:@{
        UIFontDescriptorFeatureSettingsAttribute: @[feature]
    }];
    return [UIFont fontWithDescriptor:desc size:size];
}

static UIColor *KZDominantColorFromImage(UIImage *image) {
    if (!image || !image.CGImage) {
        return [UIColor colorWithRed:0.35 green:0.78 blue:1.0 alpha:1.0];
    }
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    unsigned char pixel[4] = {0, 0, 0, 0};
    CGContextRef ctx = CGBitmapContextCreate(pixel, 1, 1, 8, 4, colorSpace,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(colorSpace);
    if (!ctx) return [UIColor colorWithRed:0.35 green:0.78 blue:1.0 alpha:1.0];
    CGContextSetInterpolationQuality(ctx, kCGInterpolationMedium);
    CGContextDrawImage(ctx, CGRectMake(0, 0, 1, 1), image.CGImage);
    CGContextRelease(ctx);

    UIColor *raw = [UIColor colorWithRed:pixel[0]/255.0 green:pixel[1]/255.0 blue:pixel[2]/255.0 alpha:1.0];
    CGFloat h = 0, s = 0, v = 0, a = 1;
    if ([raw getHue:&h saturation:&s brightness:&v alpha:&a]) {
        if (s < 0.30) s = 0.30;
        if (v < 0.78) v = 0.88;
        return [UIColor colorWithHue:h saturation:s brightness:v alpha:1.0];
    }
    return [UIColor whiteColor];
}

static NSString *KZFormatDuration(NSTimeInterval seconds) {
    if (!isfinite(seconds) || seconds < 0) seconds = 0;
    NSInteger total = (NSInteger)floor(seconds);
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(total / 60), (long)(total % 60)];
}

@interface KZIslandPillView () <KZIslandFlashlightViewDelegate, KZIslandProgressBarDelegate>

@property (nonatomic, assign) KZIslandMode currentMode;

@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UIView *solidBackgroundView;
@property (nonatomic, strong) CAGradientLayer *liquidSheenLayer;
@property (nonatomic, strong) CAGradientLayer *bottomBounceLayer;
@property (nonatomic, strong) CAGradientLayer *rimGradientLayer;
@property (nonatomic, strong) CAShapeLayer *rimMaskLayer;
@property (nonatomic, strong) CAShapeLayer *innerRimLayer;
@property (nonatomic, strong) UIView *contentContainer;

// Idle
@property (nonatomic, strong) UIView *idleView;
@property (nonatomic, strong) UILabel *idleClockLabel;
@property (nonatomic, strong) UILabel *idleBatteryLabel;
@property (nonatomic, strong) UIView *cameraDotView;
@property (nonatomic, strong) UIView *sensorDotView;
@property (nonatomic, strong) UIView *statusDotView;

// Compact music
@property (nonatomic, strong) UIView *compactMusicView;
@property (nonatomic, strong) UIImageView *compactArtworkView;
@property (nonatomic, strong) KZIslandAudioVisualizer *compactVisualizer;

// Expanded music
@property (nonatomic, strong) UIView *expandedMusicView;
@property (nonatomic, strong) UIImageView *expandedArtworkView;
@property (nonatomic, strong) UILabel *expandedTitleLabel;
@property (nonatomic, strong) UILabel *expandedArtistLabel;
@property (nonatomic, strong) UILabel *routeBadgeLabel;
@property (nonatomic, strong) KZIslandAudioVisualizer *expandedVisualizer;
@property (nonatomic, strong) KZIslandProgressBar *progressBar;
@property (nonatomic, strong) UILabel *elapsedLabel;
@property (nonatomic, strong) UILabel *remainingLabel;
@property (nonatomic, strong) UIButton *prevButton;
@property (nonatomic, strong) UIButton *playPauseButton;
@property (nonatomic, strong) UIButton *nextButton;

// Notice pill
@property (nonatomic, strong) UIView *noticeView;
@property (nonatomic, strong) UIImageView *noticeIconView;
@property (nonatomic, strong) UILabel *noticeTitleLabel;
@property (nonatomic, strong) UILabel *noticeSubtitleLabel;

// Volume HUD pill (interactive drag!)
@property (nonatomic, strong) UIView *volumeView;
@property (nonatomic, strong) UIImageView *volumeIconView;
@property (nonatomic, strong) UIProgressView *volumeProgressView;
@property (nonatomic, strong) UILabel *volumePercentLabel;

// Brightness HUD pill (interactive drag!)
@property (nonatomic, strong) UIView *brightnessView;
@property (nonatomic, strong) UIImageView *brightnessIconView;
@property (nonatomic, strong) UIProgressView *brightnessProgressView;
@property (nonatomic, strong) UILabel *brightnessPercentLabel;

// Call pill (active)
@property (nonatomic, strong) UIView *callView;
@property (nonatomic, strong) UIImageView *callIconView;
@property (nonatomic, strong) UILabel *callNameLabel;
@property (nonatomic, strong) UILabel *callTimerLabel;

// Incoming Call Banner with Answer & Decline buttons
@property (nonatomic, strong) UIView *incomingCallView;
@property (nonatomic, strong) UIView *incomingAvatarBadge;
@property (nonatomic, strong) UIImageView *incomingAvatarIcon;
@property (nonatomic, strong) UILabel *incomingCallerLabel;
@property (nonatomic, strong) UILabel *incomingSubtitleLabel;
@property (nonatomic, strong) UIButton *incomingDeclineButton;
@property (nonatomic, strong) UIButton *incomingAnswerButton;

// Flashlight panel matching reference screenshot
@property (nonatomic, strong) KZIslandFlashlightView *flashlightView;

// Timer Compact & Expanded (optimized zero-overlap layout)
@property (nonatomic, strong) UIView *timerCompactView;
@property (nonatomic, strong) UIImageView *timerCompactIcon;
@property (nonatomic, strong) UILabel *timerCompactLabel;

@property (nonatomic, strong) UIView *timerExpandedView;
@property (nonatomic, strong) UIImageView *timerHeaderIcon;
@property (nonatomic, strong) UILabel *timerTitleLabel;
@property (nonatomic, strong) UILabel *timerBigLabel;
@property (nonatomic, strong) UIProgressView *timerProgressBar;
@property (nonatomic, strong) UIButton *timerPauseButton;
@property (nonatomic, strong) UIButton *timerCancelButton;
@property (nonatomic, strong) UIStackView *timerPresetStack;

// Quick Actions Deck (5 adaptive icon-only Liquid Glass tiles)
@property (nonatomic, strong) UIView *quickActionsView;
@property (nonatomic, strong) NSArray<UIButton *> *quickButtons;
@property (nonatomic, strong) NSArray<UIImageView *> *quickIconViews;
@property (nonatomic, assign) BOOL qaFlashOn;
@property (nonatomic, assign) BOOL qaMuted;
@property (nonatomic, assign) BOOL qaTimerRunning;

@property (nonatomic, strong) UIColor *accentColor;
@property (nonatomic, strong) UIColor *currentNoticeColor;
@property (nonatomic, strong) UIColor *primaryTextColor;
@property (nonatomic, strong) UIColor *secondaryTextColor;
@property (nonatomic, assign) BOOL isLightStyle;
@property (nonatomic, assign) BOOL isPlaying;
@property (nonatomic, assign) BOOL isScrubbing;
@property (nonatomic, assign) NSTimeInterval currentDuration;

@end

@implementation KZIslandPillView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _currentMode = KZIslandModeIdle;
        _accentColor = [UIColor colorWithRed:0.35 green:0.78 blue:1.0 alpha:1.0];
        _currentNoticeColor = [UIColor whiteColor];
        _primaryTextColor = [UIColor whiteColor];
        _secondaryTextColor = [UIColor colorWithWhite:0.75 alpha:1.0];

        self.clipsToBounds = YES;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.masksToBounds = YES;

        [self setupBackgrounds];
        [self setupIdleView];
        [self setupCompactMusicView];
        [self setupExpandedMusicView];
        [self setupNoticeView];
        [self setupVolumeView];
        [self setupBrightnessView];
        [self setupCallView];
        [self setupIncomingCallView];
        [self setupFlashlightView];
        [self setupTimerViews];
        [self setupQuickActionsView];

        [self applyPreferencesAnimated:NO];
        [self transitionToMode:KZIslandModeIdle animated:NO];
    }
    return self;
}

- (void)setupBackgrounds {
    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
    self.blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
    self.blurView.userInteractionEnabled = NO;
    [self addSubview:self.blurView];

    self.solidBackgroundView = [[UIView alloc] init];
    self.solidBackgroundView.backgroundColor = [UIColor blackColor];
    self.solidBackgroundView.userInteractionEnabled = NO;
    [self addSubview:self.solidBackgroundView];

    // Top optical meniscus sheen (Liquid Glass specular catchlight)
    self.liquidSheenLayer = [CAGradientLayer layer];
    self.liquidSheenLayer.startPoint = CGPointMake(0.2, 0.0);
    self.liquidSheenLayer.endPoint = CGPointMake(0.6, 1.0);
    self.liquidSheenLayer.colors = @[
        (id)[UIColor colorWithWhite:1.0 alpha:0.26].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.06].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor
    ];
    self.liquidSheenLayer.locations = @[@0.0, @0.28, @0.65];
    [self.layer addSublayer:self.liquidSheenLayer];

    // Subtle bottom internal refraction bounce
    self.bottomBounceLayer = [CAGradientLayer layer];
    self.bottomBounceLayer.startPoint = CGPointMake(0.5, 0.6);
    self.bottomBounceLayer.endPoint = CGPointMake(0.85, 1.0);
    self.bottomBounceLayer.colors = @[
        (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.10].CGColor
    ];
    [self.layer addSublayer:self.bottomBounceLayer];

    // Inner hairline concave ring for optical lens depth
    self.innerRimLayer = [CAShapeLayer layer];
    self.innerRimLayer.fillColor = [UIColor clearColor].CGColor;
    self.innerRimLayer.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.10].CGColor;
    self.innerRimLayer.lineWidth = 0.6;
    [self.layer addSublayer:self.innerRimLayer];

    // Directional iOS 26 Navigation-Bar Rim Light (gradient masked to crisp pill stroke)
    self.rimGradientLayer = [CAGradientLayer layer];
    self.rimGradientLayer.startPoint = CGPointMake(0.0, 0.0);
    self.rimGradientLayer.endPoint = CGPointMake(1.0, 1.0);
    self.rimMaskLayer = [CAShapeLayer layer];
    self.rimMaskLayer.fillColor = [UIColor clearColor].CGColor;
    self.rimMaskLayer.strokeColor = [UIColor whiteColor].CGColor;
    self.rimMaskLayer.lineWidth = 1.4;
    self.rimGradientLayer.mask = self.rimMaskLayer;
    [self.layer addSublayer:self.rimGradientLayer];

    self.contentContainer = [[UIView alloc] init];
    self.contentContainer.backgroundColor = [UIColor clearColor];
    [self addSubview:self.contentContainer];
}

- (void)setupIdleView {
    self.idleView = [[UIView alloc] init];
    [self.contentContainer addSubview:self.idleView];

    self.idleClockLabel = [[UILabel alloc] init];
    self.idleClockLabel.font = KZRoundedClockFont(12.5, UIFontWeightSemibold);
    self.idleClockLabel.textColor = [UIColor whiteColor];
    self.idleClockLabel.textAlignment = NSTextAlignmentCenter;
    self.idleClockLabel.adjustsFontSizeToFitWidth = YES;
    self.idleClockLabel.minimumScaleFactor = 0.72;
    self.idleClockLabel.text = @"00:00";
    [self.idleView addSubview:self.idleClockLabel];

    self.idleBatteryLabel = [[UILabel alloc] init];
    self.idleBatteryLabel.font = KZRoundedClockFont(10.5, UIFontWeightSemibold);
    self.idleBatteryLabel.textColor = [UIColor systemGreenColor];
    self.idleBatteryLabel.textAlignment = NSTextAlignmentRight;
    self.idleBatteryLabel.adjustsFontSizeToFitWidth = YES;
    self.idleBatteryLabel.minimumScaleFactor = 0.75;
    self.idleBatteryLabel.hidden = YES;
    [self.idleView addSubview:self.idleBatteryLabel];

    self.cameraDotView = [[UIView alloc] init];
    self.cameraDotView.backgroundColor = [UIColor colorWithRed:0.06 green:0.09 blue:0.18 alpha:1.0];
    self.cameraDotView.layer.borderColor = [UIColor colorWithRed:0.35 green:0.45 blue:0.65 alpha:0.60].CGColor;
    self.cameraDotView.layer.borderWidth = 0.8;
    [self.idleView addSubview:self.cameraDotView];

    self.sensorDotView = [[UIView alloc] init];
    self.sensorDotView.backgroundColor = [UIColor colorWithWhite:0.11 alpha:1.0];
    self.sensorDotView.layer.borderColor = [UIColor colorWithWhite:0.24 alpha:0.5].CGColor;
    self.sensorDotView.layer.borderWidth = 0.5;
    self.sensorDotView.hidden = YES;
    [self.idleView addSubview:self.sensorDotView];

    self.statusDotView = [[UIView alloc] init];
    self.statusDotView.hidden = YES;
    [self.idleView addSubview:self.statusDotView];
}

- (void)setupCompactMusicView {
    self.compactMusicView = [[UIView alloc] init];
    [self.contentContainer addSubview:self.compactMusicView];

    self.compactArtworkView = [[UIImageView alloc] init];
    self.compactArtworkView.contentMode = UIViewContentModeScaleAspectFill;
    self.compactArtworkView.clipsToBounds = YES;
    self.compactArtworkView.layer.cornerRadius = 4.5;
    self.compactArtworkView.layer.cornerCurve = kCACornerCurveContinuous;
    self.compactArtworkView.backgroundColor = [UIColor colorWithWhite:0.18 alpha:1.0];
    self.compactArtworkView.image = [UIImage systemImageNamed:@"music.note"];
    self.compactArtworkView.tintColor = [UIColor colorWithWhite:0.85 alpha:1.0];
    [self.compactMusicView addSubview:self.compactArtworkView];

    self.compactVisualizer = [[KZIslandAudioVisualizer alloc] initWithFrame:CGRectMake(0, 0, 20, 14)];
    [self.compactMusicView addSubview:self.compactVisualizer];
}

- (void)setupExpandedMusicView {
    self.expandedMusicView = [[UIView alloc] init];
    [self.contentContainer addSubview:self.expandedMusicView];

    self.expandedArtworkView = [[UIImageView alloc] init];
    self.expandedArtworkView.contentMode = UIViewContentModeScaleAspectFill;
    self.expandedArtworkView.clipsToBounds = YES;
    self.expandedArtworkView.layer.cornerRadius = 11.0;
    self.expandedArtworkView.layer.cornerCurve = kCACornerCurveContinuous;
    self.expandedArtworkView.backgroundColor = [UIColor colorWithWhite:0.18 alpha:1.0];
    self.expandedArtworkView.userInteractionEnabled = YES;
    self.expandedArtworkView.image = [UIImage systemImageNamed:@"music.note"];
    self.expandedArtworkView.tintColor = [UIColor colorWithWhite:0.85 alpha:1.0];
    [self.expandedArtworkView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleArtworkTap)]];
    [self.expandedMusicView addSubview:self.expandedArtworkView];

    self.expandedTitleLabel = [[UILabel alloc] init];
    self.expandedTitleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    self.expandedTitleLabel.textColor = [UIColor whiteColor];
    self.expandedTitleLabel.text = @"KZIsland";
    [self.expandedMusicView addSubview:self.expandedTitleLabel];

    self.expandedArtistLabel = [[UILabel alloc] init];
    self.expandedArtistLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];
    self.expandedArtistLabel.textColor = [UIColor colorWithWhite:0.74 alpha:1.0];
    [self.expandedMusicView addSubview:self.expandedArtistLabel];

    self.routeBadgeLabel = [[UILabel alloc] init];
    self.routeBadgeLabel.font = [UIFont systemFontOfSize:9.5 weight:UIFontWeightSemibold];
    self.routeBadgeLabel.textColor = [UIColor colorWithWhite:0.72 alpha:0.9];
    self.routeBadgeLabel.textAlignment = NSTextAlignmentRight;
    [self.expandedMusicView addSubview:self.routeBadgeLabel];

    self.expandedVisualizer = [[KZIslandAudioVisualizer alloc] initWithFrame:CGRectMake(0, 0, 24, 18)];
    [self.expandedMusicView addSubview:self.expandedVisualizer];

    self.elapsedLabel = [[UILabel alloc] init];
    self.elapsedLabel.font = KZRoundedClockFont(10, UIFontWeightMedium);
    self.elapsedLabel.textColor = [UIColor colorWithWhite:0.70 alpha:1.0];
    self.elapsedLabel.text = @"0:00";
    [self.expandedMusicView addSubview:self.elapsedLabel];

    self.remainingLabel = [[UILabel alloc] init];
    self.remainingLabel.font = KZRoundedClockFont(10, UIFontWeightMedium);
    self.remainingLabel.textColor = [UIColor colorWithWhite:0.70 alpha:1.0];
    self.remainingLabel.textAlignment = NSTextAlignmentRight;
    self.remainingLabel.text = @"-0:00";
    [self.expandedMusicView addSubview:self.remainingLabel];

    self.progressBar = [[KZIslandProgressBar alloc] init];
    self.progressBar.delegate = self;
    self.progressBar.trackColor = [UIColor colorWithWhite:1.0 alpha:0.20];
    self.progressBar.fillColor = [UIColor whiteColor];
    [self.expandedMusicView addSubview:self.progressBar];

    self.prevButton = [self makeControlButton:@"backward.fill" pointSize:18 action:@selector(handlePrevTap)];
    self.playPauseButton = [self makeControlButton:@"play.fill" pointSize:22 action:@selector(handlePlayPauseTap)];
    self.nextButton = [self makeControlButton:@"forward.fill" pointSize:18 action:@selector(handleNextTap)];
    [self.expandedMusicView addSubview:self.prevButton];
    [self.expandedMusicView addSubview:self.playPauseButton];
    [self.expandedMusicView addSubview:self.nextButton];
}

- (UIButton *)makeControlButton:(NSString *)symbolName pointSize:(CGFloat)size action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold];
    UIImage *img = [[UIImage systemImageNamed:symbolName withConfiguration:cfg] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    [btn setImage:img forState:UIControlStateNormal];
    btn.tintColor = [UIColor whiteColor];
    btn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.0];
    btn.layer.cornerRadius = 23.0;
    btn.adjustsImageWhenHighlighted = NO;
    [btn addTarget:self action:@selector(handleControlTouchDown:) forControlEvents:UIControlEventTouchDown];
    [btn addTarget:self action:@selector(handleControlTouchUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (void)handleControlTouchDown:(UIButton *)btn {
    [UIView animateWithDuration:0.10 delay:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{
        btn.transform = CGAffineTransformMakeScale(0.84, 0.84);
        btn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.16];
    } completion:nil];
}

- (void)handleControlTouchUp:(UIButton *)btn {
    [UIView animateWithDuration:0.22 delay:0 usingSpringWithDamping:0.65 initialSpringVelocity:0.5 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{
        btn.transform = CGAffineTransformIdentity;
        btn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.0];
    } completion:nil];
}

- (void)setupNoticeView {
    self.noticeView = [[UIView alloc] init];
    [self.contentContainer addSubview:self.noticeView];

    self.noticeIconView = [[UIImageView alloc] init];
    self.noticeIconView.contentMode = UIViewContentModeScaleAspectFit;
    [self.noticeView addSubview:self.noticeIconView];

    self.noticeTitleLabel = [[UILabel alloc] init];
    self.noticeTitleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    self.noticeTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.noticeView addSubview:self.noticeTitleLabel];

    self.noticeSubtitleLabel = [[UILabel alloc] init];
    self.noticeSubtitleLabel.font = KZRoundedClockFont(12, UIFontWeightSemibold);
    self.noticeSubtitleLabel.textAlignment = NSTextAlignmentRight;
    [self.noticeView addSubview:self.noticeSubtitleLabel];
}

- (void)setupVolumeView {
    self.volumeView = [[UIView alloc] init];
    self.volumeView.userInteractionEnabled = YES;
    [self.contentContainer addSubview:self.volumeView];

    self.volumeIconView = [[UIImageView alloc] init];
    self.volumeIconView.contentMode = UIViewContentModeScaleAspectFit;
    [self.volumeView addSubview:self.volumeIconView];

    self.volumeProgressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.volumeProgressView.trackTintColor = [UIColor colorWithWhite:1.0 alpha:0.22];
    self.volumeProgressView.progressTintColor = [UIColor whiteColor];
    self.volumeProgressView.layer.cornerRadius = 3.0;
    self.volumeProgressView.clipsToBounds = YES;
    [self.volumeView addSubview:self.volumeProgressView];

    self.volumePercentLabel = [[UILabel alloc] init];
    self.volumePercentLabel.font = KZRoundedClockFont(11, UIFontWeightSemibold);
    self.volumePercentLabel.textAlignment = NSTextAlignmentRight;
    [self.volumeView addSubview:self.volumePercentLabel];

    [self.volumeView addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleVolumePan:)]];
}

- (void)setupBrightnessView {
    self.brightnessView = [[UIView alloc] init];
    self.brightnessView.userInteractionEnabled = YES;
    [self.contentContainer addSubview:self.brightnessView];

    self.brightnessIconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"sun.max.fill"]];
    self.brightnessIconView.contentMode = UIViewContentModeScaleAspectFit;
    self.brightnessIconView.tintColor = [UIColor systemYellowColor];
    [self.brightnessView addSubview:self.brightnessIconView];

    self.brightnessProgressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.brightnessProgressView.trackTintColor = [UIColor colorWithWhite:1.0 alpha:0.22];
    self.brightnessProgressView.progressTintColor = [UIColor systemYellowColor];
    self.brightnessProgressView.layer.cornerRadius = 3.0;
    self.brightnessProgressView.clipsToBounds = YES;
    [self.brightnessView addSubview:self.brightnessProgressView];

    self.brightnessPercentLabel = [[UILabel alloc] init];
    self.brightnessPercentLabel.font = KZRoundedClockFont(11, UIFontWeightSemibold);
    self.brightnessPercentLabel.textAlignment = NSTextAlignmentRight;
    [self.brightnessView addSubview:self.brightnessPercentLabel];

    [self.brightnessView addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleBrightnessPan:)]];
}

- (void)setupCallView {
    self.callView = [[UIView alloc] init];
    [self.contentContainer addSubview:self.callView];

    self.callIconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"phone.fill"]];
    self.callIconView.contentMode = UIViewContentModeScaleAspectFit;
    self.callIconView.tintColor = [UIColor systemGreenColor];
    [self.callView addSubview:self.callIconView];

    self.callNameLabel = [[UILabel alloc] init];
    self.callNameLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    self.callNameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.callView addSubview:self.callNameLabel];

    self.callTimerLabel = [[UILabel alloc] init];
    self.callTimerLabel.font = KZRoundedClockFont(11.5, UIFontWeightSemibold);
    self.callTimerLabel.textColor = [UIColor systemGreenColor];
    self.callTimerLabel.textAlignment = NSTextAlignmentRight;
    [self.callView addSubview:self.callTimerLabel];
}

- (UIButton *)makeCallActionButton:(NSString *)symbolName bgColor:(UIColor *)bgColor action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.backgroundColor = bgColor;
    btn.tintColor = [UIColor whiteColor];
    btn.layer.cornerRadius = 19.0;
    btn.clipsToBounds = YES;
    btn.adjustsImageWhenHighlighted = NO;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold];
    UIImage *img = [[UIImage systemImageNamed:symbolName withConfiguration:cfg] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    [btn setImage:img forState:UIControlStateNormal];
    [btn addTarget:self action:@selector(handleTileTouchDown:) forControlEvents:UIControlEventTouchDown];
    [btn addTarget:self action:@selector(handleTileTouchUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (void)setupIncomingCallView {
    self.incomingCallView = [[UIView alloc] init];
    [self.contentContainer addSubview:self.incomingCallView];

    self.incomingAvatarBadge = [[UIView alloc] init];
    self.incomingAvatarBadge.backgroundColor = [UIColor colorWithRed:0.18 green:0.82 blue:0.35 alpha:0.24];
    self.incomingAvatarBadge.layer.borderColor = [UIColor colorWithRed:0.28 green:0.88 blue:0.44 alpha:0.55].CGColor;
    self.incomingAvatarBadge.layer.borderWidth = 0.8;
    self.incomingAvatarBadge.layer.cornerRadius = 21.0;
    [self.incomingCallView addSubview:self.incomingAvatarBadge];

    UIImageSymbolConfiguration *avCfg = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightSemibold];
    self.incomingAvatarIcon = [[UIImageView alloc] initWithImage:[[UIImage systemImageNamed:@"phone.fill" withConfiguration:avCfg] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
    self.incomingAvatarIcon.contentMode = UIViewContentModeScaleAspectFit;
    self.incomingAvatarIcon.tintColor = [UIColor systemGreenColor];
    [self.incomingAvatarBadge addSubview:self.incomingAvatarIcon];

    self.incomingCallerLabel = [[UILabel alloc] init];
    self.incomingCallerLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold];
    self.incomingCallerLabel.textColor = [UIColor whiteColor];
    self.incomingCallerLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    self.incomingCallerLabel.text = @"Cuộc gọi đến";
    [self.incomingCallView addSubview:self.incomingCallerLabel];

    self.incomingSubtitleLabel = [[UILabel alloc] init];
    self.incomingSubtitleLabel.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightMedium];
    self.incomingSubtitleLabel.textColor = [UIColor colorWithRed:0.35 green:0.92 blue:0.52 alpha:1.0];
    self.incomingSubtitleLabel.text = @"Cuộc gọi đến";
    [self.incomingCallView addSubview:self.incomingSubtitleLabel];

    self.incomingDeclineButton = [self makeCallActionButton:@"phone.down.fill" bgColor:[UIColor systemRedColor] action:@selector(handleDeclineCallTap)];
    self.incomingAnswerButton = [self makeCallActionButton:@"phone.fill" bgColor:[UIColor systemGreenColor] action:@selector(handleAnswerCallTap)];
    [self.incomingCallView addSubview:self.incomingDeclineButton];
    [self.incomingCallView addSubview:self.incomingAnswerButton];
}

- (void)handleTileTouchDown:(UIButton *)btn {
    [UIView animateWithDuration:0.09 delay:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{
        btn.transform = CGAffineTransformMakeScale(0.88, 0.88);
        btn.alpha = 0.72;
    } completion:nil];
}

- (void)handleTileTouchUp:(UIButton *)btn {
    [UIView animateWithDuration:0.20 delay:0 usingSpringWithDamping:0.65 initialSpringVelocity:0.5 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{
        btn.transform = CGAffineTransformIdentity;
        btn.alpha = 1.0;
    } completion:nil];
}

- (void)setupFlashlightView {
    self.flashlightView = [[KZIslandFlashlightView alloc] init];
    self.flashlightView.delegate = self;
    [self.contentContainer addSubview:self.flashlightView];
}

- (void)setupTimerViews {
    // Compact timer pill
    self.timerCompactView = [[UIView alloc] init];
    [self.contentContainer addSubview:self.timerCompactView];

    self.timerCompactIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"timer"]];
    self.timerCompactIcon.tintColor = [UIColor systemOrangeColor];
    self.timerCompactIcon.contentMode = UIViewContentModeScaleAspectFit;
    [self.timerCompactView addSubview:self.timerCompactIcon];

    self.timerCompactLabel = [[UILabel alloc] init];
    self.timerCompactLabel.font = KZRoundedClockFont(12.5, UIFontWeightSemibold);
    self.timerCompactLabel.textColor = [UIColor systemOrangeColor];
    self.timerCompactLabel.textAlignment = NSTextAlignmentRight;
    [self.timerCompactView addSubview:self.timerCompactLabel];

    // Expanded timer card (4 clean non-overlapping rows)
    self.timerExpandedView = [[UIView alloc] init];
    [self.contentContainer addSubview:self.timerExpandedView];

    UIImageSymbolConfiguration *hdrCfg = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold];
    self.timerHeaderIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"timer" withConfiguration:hdrCfg]];
    self.timerHeaderIcon.tintColor = [UIColor systemOrangeColor];
    self.timerHeaderIcon.contentMode = UIViewContentModeScaleAspectFit;
    [self.timerExpandedView addSubview:self.timerHeaderIcon];

    self.timerTitleLabel = [[UILabel alloc] init];
    self.timerTitleLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
    self.timerTitleLabel.textColor = [UIColor systemOrangeColor];
    self.timerTitleLabel.text = @"Hẹn giờ nhanh";
    [self.timerExpandedView addSubview:self.timerTitleLabel];

    self.timerBigLabel = [[UILabel alloc] init];
    self.timerBigLabel.font = KZRoundedClockFont(27, UIFontWeightSemibold);
    self.timerBigLabel.textColor = [UIColor whiteColor];
    self.timerBigLabel.textAlignment = NSTextAlignmentRight;
    self.timerBigLabel.text = @"00:00";
    [self.timerExpandedView addSubview:self.timerBigLabel];

    self.timerProgressBar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.timerProgressBar.trackTintColor = [UIColor colorWithWhite:1.0 alpha:0.18];
    self.timerProgressBar.progressTintColor = [UIColor systemOrangeColor];
    self.timerProgressBar.layer.cornerRadius = 2.5;
    self.timerProgressBar.clipsToBounds = YES;
    [self.timerExpandedView addSubview:self.timerProgressBar];

    self.timerPauseButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.timerPauseButton.backgroundColor = [UIColor colorWithRed:1.0 green:0.62 blue:0.04 alpha:0.24];
    self.timerPauseButton.tintColor = [UIColor systemOrangeColor];
    self.timerPauseButton.titleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
    self.timerPauseButton.layer.cornerRadius = 17.0;
    [self.timerPauseButton setTitle:@" Tạm dừng" forState:UIControlStateNormal];
    [self.timerPauseButton setImage:[UIImage systemImageNamed:@"pause.fill"] forState:UIControlStateNormal];
    [self.timerPauseButton addTarget:self action:@selector(handleTimerPauseTap) forControlEvents:UIControlEventTouchUpInside];
    [self.timerExpandedView addSubview:self.timerPauseButton];

    self.timerCancelButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.timerCancelButton.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.15];
    self.timerCancelButton.tintColor = [UIColor whiteColor];
    self.timerCancelButton.titleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
    self.timerCancelButton.layer.cornerRadius = 17.0;
    [self.timerCancelButton setTitle:@" Huỷ" forState:UIControlStateNormal];
    [self.timerCancelButton setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
    [self.timerCancelButton addTarget:self action:@selector(handleTimerCancelTap) forControlEvents:UIControlEventTouchUpInside];
    [self.timerExpandedView addSubview:self.timerCancelButton];

    NSMutableArray *presetBtns = [NSMutableArray array];
    NSArray *labels = @[@"1p", @"5p", @"10p", @"15p"];
    NSArray *tags = @[@60, @300, @600, @900];
    for (NSUInteger i = 0; i < labels.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        [b setTitle:labels[i] forState:UIControlStateNormal];
        b.titleLabel.font = KZRoundedClockFont(12.5, UIFontWeightSemibold);
        b.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.14];
        [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        b.layer.cornerRadius = 14.0;
        b.tag = [tags[i] integerValue];
        [b addTarget:self action:@selector(handleTimerPresetTap:) forControlEvents:UIControlEventTouchUpInside];
        [presetBtns addObject:b];
    }
    self.timerPresetStack = [[UIStackView alloc] initWithArrangedSubviews:presetBtns];
    self.timerPresetStack.axis = UILayoutConstraintAxisHorizontal;
    self.timerPresetStack.distribution = UIStackViewDistributionFillEqually;
    self.timerPresetStack.spacing = 8.0;
    [self.timerExpandedView addSubview:self.timerPresetStack];
}

- (void)setupQuickActionsView {
    self.quickActionsView = [[UIView alloc] init];
    [self.contentContainer addSubview:self.quickActionsView];

    NSArray *icons = @[@"flashlight.off.fill", @"timer", @"bell.fill", @"camera.viewfinder", @"gearshape.fill"];
    NSArray *titles = @[@"Đèn pin", @"Hẹn giờ", @"Im lặng", @"Chụp màn hình", @"Cài đặt"];
    NSMutableArray<UIButton *> *btns = [NSMutableArray array];
    NSMutableArray<UIImageView *> *iconViews = [NSMutableArray array];

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightSemibold];
    for (NSUInteger i = 0; i < icons.count; i++) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.11];
        btn.layer.cornerRadius = 16.0;
        btn.layer.cornerCurve = kCACornerCurveContinuous;
        btn.layer.borderWidth = 0.75;
        btn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
        btn.clipsToBounds = YES;
        btn.adjustsImageWhenHighlighted = NO;
        btn.tag = (NSInteger)i;
        btn.accessibilityLabel = titles[i];

        UIImageView *iv = [[UIImageView alloc] init];
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iv.userInteractionEnabled = NO;
        iv.image = [[UIImage systemImageNamed:icons[i] withConfiguration:cfg] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        iv.tintColor = [UIColor whiteColor];
        [btn addSubview:iv];

        [btn addTarget:self action:@selector(handleTileTouchDown:) forControlEvents:UIControlEventTouchDown];
        [btn addTarget:self action:@selector(handleTileTouchUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
        [btn addTarget:self action:@selector(handleQuickActionTap:) forControlEvents:UIControlEventTouchUpInside];

        [self.quickActionsView addSubview:btn];
        [btns addObject:btn];
        [iconViews addObject:iv];
    }
    self.quickButtons = [btns copy];
    self.quickIconViews = [iconViews copy];
}

#pragma mark - Sizing

- (CGSize)desiredSizeForMode:(KZIslandMode)mode containerWidth:(CGFloat)containerWidth {
    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];
    CGFloat s = p.globalScale;
    CGFloat maxW = MAX(200.0, containerWidth - 16.0);

    switch (mode) {
        case KZIslandModeIdle:
            return CGSizeMake(MIN(maxW, p.pillWidth), p.pillHeight);
        case KZIslandModeCompactMusic:
            return CGSizeMake(MIN(maxW, MAX(124.0, (p.pillWidth + 52.0) * s)), MAX(24.0, (p.pillHeight + 4.0) * s));
        case KZIslandModeExpandedMusic:
            return CGSizeMake(MIN(maxW, 342.0 * s), MAX(144.0, 158.0 * s));
        case KZIslandModeNotice:
            return CGSizeMake(MIN(maxW, 224.0 * s), MAX(28.0, 32.0 * s));
        case KZIslandModeVolumeHUD:
        case KZIslandModeBrightnessHUD:
            return CGSizeMake(MIN(maxW, 216.0 * s), MAX(28.0, 32.0 * s));
        case KZIslandModeActiveCall:
            return CGSizeMake(MIN(maxW, 220.0 * s), MAX(28.0, 32.0 * s));
        case KZIslandModeIncomingCall:
            return CGSizeMake(MIN(maxW, MAX(304.0, 342.0 * s)), MAX(62.0, 68.0 * s));
        case KZIslandModeFlashlightCard:
            // Sleek compact Dynamic Island flashlight card
            return CGSizeMake(MIN(containerWidth - 20.0, 246.0), 188.0);
        case KZIslandModeTimerCompact:
            return CGSizeMake(MIN(maxW, 148.0 * s), MAX(26.0, 29.0 * s));
        case KZIslandModeTimerExpanded:
            // Fixed spacious height so buttons & preset chips NEVER overlap at any scale
            return CGSizeMake(MIN(maxW, MAX(286.0, 316.0 * s)), 166.0);
        case KZIslandModeQuickActions:
            return CGSizeMake(MIN(maxW, MAX(278.0, 298.0 * s)), 64.0);
    }
}

#pragma mark - Styles & Preferences

- (void)applyVisualStyle {
    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];
    KZIslandVisualStyle style = p.visualStyle;
    BOOL isFlashlight = (self.currentMode == KZIslandModeFlashlightCard);
    BOOL light = (!isFlashlight && style == KZIslandVisualStyleLightGlass);
    self.isLightStyle = light;

    self.primaryTextColor = light ? [UIColor colorWithWhite:0.08 alpha:1.0] : [UIColor whiteColor];
    self.secondaryTextColor = light ? [UIColor colorWithWhite:0.25 alpha:0.9] : [UIColor colorWithWhite:0.74 alpha:1.0];

    self.liquidSheenLayer.hidden = YES;
    self.bottomBounceLayer.hidden = YES;
    self.rimGradientLayer.hidden = YES;
    self.innerRimLayer.hidden = YES;
    self.layer.borderWidth = 0.0;
    self.idleClockLabel.layer.shadowOpacity = 0.0;
    self.expandedTitleLabel.layer.shadowOpacity = 0.0;

    if (isFlashlight) {
        self.blurView.hidden = YES;
        self.solidBackgroundView.hidden = NO;
        self.solidBackgroundView.backgroundColor = [UIColor blackColor];
        self.solidBackgroundView.alpha = 1.0;
        self.rimGradientLayer.hidden = NO;
        self.rimMaskLayer.lineWidth = 1.0;
        self.rimGradientLayer.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:0.36].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.06].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.18].CGColor
        ];
        self.rimGradientLayer.locations = @[@0.0, @0.5, @1.0];
        return;
    }

    switch (style) {
        case KZIslandVisualStyleOLED:
            self.blurView.hidden = YES;
            self.solidBackgroundView.hidden = NO;
            self.solidBackgroundView.backgroundColor = [UIColor blackColor];
            self.solidBackgroundView.alpha = p.backgroundAlpha;
            if (p.showSubtleBorder) {
                self.layer.borderWidth = 0.55;
                self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.15].CGColor;
            }
            break;

        case KZIslandVisualStyleLiquidGlass:
            // True see-through iOS 26 dark Liquid Glass + directional nav-bar rim light!
            self.blurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
            self.blurView.hidden = NO;
            self.blurView.alpha = 1.0;
            self.solidBackgroundView.hidden = NO;
            self.solidBackgroundView.backgroundColor = [UIColor colorWithRed:0.04 green:0.05 blue:0.08 alpha:0.16];
            self.solidBackgroundView.alpha = 1.0;
            self.liquidSheenLayer.hidden = NO;
            self.bottomBounceLayer.hidden = NO;
            self.innerRimLayer.hidden = NO;
            self.innerRimLayer.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.12].CGColor;
            self.rimGradientLayer.hidden = NO;
            self.rimMaskLayer.lineWidth = 1.45;
            self.rimGradientLayer.colors = @[
                (id)[UIColor colorWithWhite:1.0 alpha:0.86].CGColor,
                (id)[UIColor colorWithRed:0.84 green:0.93 blue:1.0 alpha:0.36].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.06].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.18].CGColor,
                (id)[UIColor colorWithRed:0.88 green:0.94 blue:1.0 alpha:0.56].CGColor
            ];
            self.rimGradientLayer.locations = @[@0.0, @0.22, @0.50, @0.78, @1.0];
            self.idleClockLabel.layer.shadowColor = [UIColor blackColor].CGColor;
            self.idleClockLabel.layer.shadowOpacity = 0.42;
            self.idleClockLabel.layer.shadowRadius = 2.0;
            self.idleClockLabel.layer.shadowOffset = CGSizeMake(0, 0.8);
            self.expandedTitleLabel.layer.shadowColor = [UIColor blackColor].CGColor;
            self.expandedTitleLabel.layer.shadowOpacity = 0.35;
            self.expandedTitleLabel.layer.shadowRadius = 1.8;
            self.expandedTitleLabel.layer.shadowOffset = CGSizeMake(0, 0.8);
            break;

        case KZIslandVisualStyleNeonGlow: {
            self.blurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
            self.blurView.hidden = NO;
            self.blurView.alpha = 1.0;
            self.solidBackgroundView.hidden = NO;
            self.solidBackgroundView.backgroundColor = [UIColor colorWithWhite:0.02 alpha:0.28];
            self.solidBackgroundView.alpha = 1.0;
            UIColor *glow = (self.currentMode == KZIslandModeNotice) ? self.currentNoticeColor : self.accentColor;
            self.liquidSheenLayer.hidden = NO;
            self.bottomBounceLayer.hidden = NO;
            self.rimGradientLayer.hidden = NO;
            self.rimMaskLayer.lineWidth = 1.8;
            self.rimGradientLayer.colors = @[
                (id)[glow colorWithAlphaComponent:0.95].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.35].CGColor,
                (id)[glow colorWithAlphaComponent:0.45].CGColor,
                (id)[glow colorWithAlphaComponent:0.92].CGColor
            ];
            self.rimGradientLayer.locations = @[@0.0, @0.35, @0.65, @1.0];
            break;
        }

        case KZIslandVisualStyleTitanium:
            self.blurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark];
            self.blurView.hidden = NO;
            self.blurView.alpha = 1.0;
            self.solidBackgroundView.hidden = NO;
            self.solidBackgroundView.backgroundColor = [UIColor colorWithRed:0.07 green:0.08 blue:0.11 alpha:0.32];
            self.solidBackgroundView.alpha = 1.0;
            self.liquidSheenLayer.hidden = NO;
            self.rimGradientLayer.hidden = NO;
            self.rimMaskLayer.lineWidth = 1.5;
            self.rimGradientLayer.colors = @[
                (id)[UIColor colorWithRed:0.90 green:0.93 blue:0.96 alpha:0.82].CGColor,
                (id)[UIColor colorWithRed:0.42 green:0.46 blue:0.52 alpha:0.34].CGColor,
                (id)[UIColor colorWithRed:0.24 green:0.26 blue:0.30 alpha:0.18].CGColor,
                (id)[UIColor colorWithRed:0.78 green:0.82 blue:0.88 alpha:0.68].CGColor
            ];
            self.rimGradientLayer.locations = @[@0.0, @0.32, @0.62, @1.0];
            break;

        case KZIslandVisualStyleMinimal:
            self.blurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
            self.blurView.hidden = NO;
            self.blurView.alpha = 1.0;
            self.solidBackgroundView.hidden = NO;
            self.solidBackgroundView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.10];
            self.solidBackgroundView.alpha = 1.0;
            break;

        case KZIslandVisualStyleLightGlass:
            // True see-through iOS 26 light Liquid Glass + bright specular rim!
            self.blurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialLight];
            self.blurView.hidden = NO;
            self.blurView.alpha = 1.0;
            self.solidBackgroundView.hidden = NO;
            self.solidBackgroundView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
            self.solidBackgroundView.alpha = 1.0;
            self.liquidSheenLayer.hidden = NO;
            self.bottomBounceLayer.hidden = NO;
            self.innerRimLayer.hidden = NO;
            self.innerRimLayer.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.28].CGColor;
            self.rimGradientLayer.hidden = NO;
            self.rimMaskLayer.lineWidth = 1.5;
            self.rimGradientLayer.colors = @[
                (id)[UIColor colorWithWhite:1.0 alpha:0.98].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.42].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.12].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.30].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.84].CGColor
            ];
            self.rimGradientLayer.locations = @[@0.0, @0.24, @0.50, @0.78, @1.0];
            break;
    }

    self.idleClockLabel.textColor = self.primaryTextColor;
    self.expandedTitleLabel.textColor = self.primaryTextColor;
    self.expandedArtistLabel.textColor = self.secondaryTextColor;
    self.routeBadgeLabel.textColor = self.secondaryTextColor;
    self.elapsedLabel.textColor = self.secondaryTextColor;
    self.remainingLabel.textColor = self.secondaryTextColor;
    self.prevButton.tintColor = self.primaryTextColor;
    self.playPauseButton.tintColor = self.primaryTextColor;
    self.nextButton.tintColor = self.primaryTextColor;
    self.noticeTitleLabel.textColor = self.primaryTextColor;
    self.volumePercentLabel.textColor = self.primaryTextColor;
    self.brightnessPercentLabel.textColor = self.primaryTextColor;
    self.callNameLabel.textColor = self.primaryTextColor;
    self.incomingCallerLabel.textColor = self.primaryTextColor;
    self.incomingSubtitleLabel.textColor = light ? [UIColor colorWithRed:0.06 green:0.56 blue:0.22 alpha:1.0]
                                                 : [UIColor colorWithRed:0.35 green:0.92 blue:0.52 alpha:1.0];
    self.timerBigLabel.textColor = self.primaryTextColor;
    self.timerCancelButton.tintColor = self.primaryTextColor;
    self.timerCancelButton.backgroundColor = light ? [UIColor colorWithWhite:0.0 alpha:0.08] : [UIColor colorWithWhite:1.0 alpha:0.15];
    for (UIView *sub in self.timerPresetStack.arrangedSubviews) {
        if ([sub isKindOfClass:[UIButton class]]) {
            UIButton *b = (UIButton *)sub;
            b.backgroundColor = light ? [UIColor colorWithWhite:0.0 alpha:0.08] : [UIColor colorWithWhite:1.0 alpha:0.14];
            [b setTitleColor:self.primaryTextColor forState:UIControlStateNormal];
        }
    }
    UIColor *trackCol = light ? [UIColor colorWithWhite:0.0 alpha:0.14] : [UIColor colorWithWhite:1.0 alpha:0.20];
    self.progressBar.trackColor = trackCol;
    self.volumeProgressView.trackTintColor = trackCol;
    self.brightnessProgressView.trackTintColor = trackCol;
    self.timerProgressBar.trackTintColor = trackCol;

    [self refreshQuickActionAppearance];
}

- (void)applyPreferencesAnimated:(BOOL)animated {
    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];

    void (^applyBlock)(void) = ^{
        [self applyVisualStyle];

        // Clock shows across ALL visual styles when alwaysShowClock is ON (unless AutoHide)
        BOOL wantsClock = (p.idleStyle == KZIslandIdleStyleMiniClock ||
                           p.idleStyle == KZIslandIdleStyleClockBattery ||
                           (p.alwaysShowClock && p.idleStyle != KZIslandIdleStyleAutoHide));
        BOOL showBat = (p.idleStyle == KZIslandIdleStyleClockBattery);
        BOOL mergedCam = p.mergeCameraWithClock;
        BOOL dualCam = (p.idleStyle == KZIslandIdleStyleDualCamera);

        self.idleClockLabel.hidden = !wantsClock;
        self.idleBatteryLabel.hidden = !showBat;
        self.cameraDotView.hidden = !mergedCam;
        self.sensorDotView.hidden = !(mergedCam && dualCam);

        if (mergedCam) {
            BOOL light = (p.visualStyle == KZIslandVisualStyleLightGlass);
            UIColor *fill = nil;
            UIColor *rim = nil;
            switch (p.cameraDotColor) {
                case KZIslandCameraColorBlack:
                    fill = [UIColor colorWithWhite:0.03 alpha:1.0];
                    rim = [UIColor colorWithWhite:(light ? 0.35 : 0.45) alpha:0.55];
                    break;
                case KZIslandCameraColorBlue:
                    fill = [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:1.0];
                    rim = [UIColor colorWithRed:0.45 green:0.78 blue:1.0 alpha:0.75];
                    break;
                case KZIslandCameraColorGreen:
                    fill = [UIColor colorWithRed:0.19 green:0.82 blue:0.35 alpha:1.0];
                    rim = [UIColor colorWithRed:0.56 green:0.95 blue:0.65 alpha:0.75];
                    break;
                case KZIslandCameraColorAmber:
                    fill = [UIColor colorWithRed:1.0 green:0.62 blue:0.04 alpha:1.0];
                    rim = [UIColor colorWithRed:1.0 green:0.82 blue:0.42 alpha:0.78];
                    break;
                case KZIslandCameraColorPurple:
                    fill = [UIColor colorWithRed:0.75 green:0.35 blue:0.95 alpha:1.0];
                    rim = [UIColor colorWithRed:0.88 green:0.65 blue:1.0 alpha:0.78];
                    break;
                case KZIslandCameraColorSilver:
                    fill = [UIColor colorWithRed:0.88 green:0.90 blue:0.94 alpha:1.0];
                    rim = [UIColor colorWithWhite:(light ? 0.50 : 1.0) alpha:0.85];
                    break;
                case KZIslandCameraColorAppleNavy:
                default:
                    fill = [UIColor colorWithRed:0.06 green:0.10 blue:0.22 alpha:1.0];
                    rim = [UIColor colorWithRed:0.38 green:0.52 blue:0.78 alpha:0.68];
                    break;
            }
            self.cameraDotView.backgroundColor = fill;
            self.cameraDotView.layer.borderColor = rim.CGColor;
            self.cameraDotView.layer.borderWidth = 0.85;
            self.sensorDotView.backgroundColor = [UIColor colorWithWhite:(light ? 0.25 : 0.14) alpha:1.0];
            self.sensorDotView.layer.borderColor = [UIColor colorWithWhite:(light ? 0.5 : 0.35) alpha:0.55].CGColor;
        }

        UIColor *tint = p.albumTintEnabled ? self.accentColor : self.primaryTextColor;
        self.compactVisualizer.barColor = tint;
        self.expandedVisualizer.barColor = tint;
        self.progressBar.fillColor = tint;

        [self updateCornerRadiusForCurrentMode];
        [self setNeedsLayout];
    };

    if (animated) {
        [UIView animateWithDuration:0.22 animations:applyBlock];
    } else {
        applyBlock();
    }
}

- (void)updateCornerRadiusForCurrentMode {
    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];
    if (self.currentMode == KZIslandModeFlashlightCard) {
        self.layer.cornerRadius = 34.0;
    } else if (self.currentMode == KZIslandModeExpandedMusic) {
        self.layer.cornerRadius = 30.0;
    } else if (self.currentMode == KZIslandModeTimerExpanded) {
        self.layer.cornerRadius = 28.0;
    } else if (self.currentMode == KZIslandModeQuickActions) {
        self.layer.cornerRadius = 26.0;
    } else if (self.currentMode == KZIslandModeIncomingCall) {
        self.layer.cornerRadius = MIN(32.0, CGRectGetHeight(self.bounds) * 0.5);
    } else if (self.currentMode == KZIslandModeIdle) {
        self.layer.cornerRadius = MIN(p.cornerRadius, CGRectGetHeight(self.bounds) * 0.5);
    } else {
        self.layer.cornerRadius = MIN(CGRectGetHeight(self.bounds) * 0.5, 22.0);
    }
}

#pragma mark - Layout

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    CGFloat w = CGRectGetWidth(bounds);
    CGFloat h = CGRectGetHeight(bounds);

    self.blurView.frame = bounds;
    self.solidBackgroundView.frame = bounds;
    self.contentContainer.frame = bounds;

    [self updateCornerRadiusForCurrentMode];
    CGFloat cr = self.layer.cornerRadius;
    UIBezierPath *outerRim = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(bounds, 0.65, 0.65)
                                                        cornerRadius:MAX(0, cr - 0.65)];
    UIBezierPath *innerRim = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(bounds, 1.8, 1.8)
                                                        cornerRadius:MAX(0, cr - 1.8)];

    CAAnimation *boundsAnim = [self.layer animationForKey:@"bounds.size"]
                           ?: [self.layer animationForKey:@"bounds"]
                           ?: [self.layer animationForKey:@"frame"];
    NSArray<CALayer *> *glassLayers = @[
        self.liquidSheenLayer, self.bottomBounceLayer,
        self.rimGradientLayer, self.rimMaskLayer, self.innerRimLayer
    ];

    if ([boundsAnim isKindOfClass:[CABasicAnimation class]] && w > 1.0 && h > 1.0) {
        CGPoint center = CGPointMake(w * 0.5, h * 0.5);
        for (CALayer *gl in glassLayers) {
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
        if (self.rimMaskLayer.path) {
            CABasicAnimation *outerPathAnim = (CABasicAnimation *)[boundsAnim copy];
            outerPathAnim.keyPath = @"path";
            outerPathAnim.fromValue = (__bridge id)self.rimMaskLayer.path;
            outerPathAnim.toValue = (__bridge id)outerRim.CGPath;
            [self.rimMaskLayer addAnimation:outerPathAnim forKey:@"path"];
        }
        if (self.innerRimLayer.path) {
            CABasicAnimation *innerPathAnim = (CABasicAnimation *)[boundsAnim copy];
            innerPathAnim.keyPath = @"path";
            innerPathAnim.fromValue = (__bridge id)self.innerRimLayer.path;
            innerPathAnim.toValue = (__bridge id)innerRim.CGPath;
            [self.innerRimLayer addAnimation:innerPathAnim forKey:@"path"];
        }
    }

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (CALayer *gl in glassLayers) {
        gl.frame = bounds;
    }
    self.rimMaskLayer.path = outerRim.CGPath;
    self.innerRimLayer.path = innerRim.CGPath;
    [CATransaction commit];

    // Idle: merged camera dot on right side OR clean centered clock when detached
    self.idleView.frame = bounds;
    CGFloat dotSize = 5.0;
    CGFloat leftPad = self.statusDotView.hidden ? 10.0 : 16.0;
    self.statusDotView.frame = CGRectMake(7.0, (h - dotSize) * 0.5, dotSize, dotSize);
    self.statusDotView.layer.cornerRadius = dotSize * 0.5;

    CGFloat rightPad = 10.0;
    if (!self.cameraDotView.hidden) {
        CGFloat camSize = MAX(8.0, MIN(11.5, h * 0.46));
        CGFloat sensSize = MAX(6.0, MIN(8.5, h * 0.34));
        CGFloat camRightMargin = 7.0;
        self.cameraDotView.frame = CGRectMake(w - camSize - camRightMargin, (h - camSize) * 0.5, camSize, camSize);
        self.cameraDotView.layer.cornerRadius = camSize * 0.5;
        rightPad = camSize + camRightMargin + 5.0;

        if (!self.sensorDotView.hidden) {
            self.sensorDotView.frame = CGRectMake(CGRectGetMinX(self.cameraDotView.frame) - sensSize - 4.0, (h - sensSize) * 0.5, sensSize, sensSize);
            self.sensorDotView.layer.cornerRadius = sensSize * 0.5;
            rightPad += sensSize + 5.0;
        }
    }

    CGFloat availW = MAX(24.0, w - leftPad - rightPad);
    if (!self.idleBatteryLabel.hidden) {
        CGFloat clockW = availW * 0.54;
        self.idleClockLabel.frame = CGRectMake(leftPad, 0, clockW, h);
        self.idleClockLabel.textAlignment = NSTextAlignmentLeft;
        self.idleBatteryLabel.frame = CGRectMake(leftPad + clockW, 0, availW - clockW, h);
        self.idleBatteryLabel.textAlignment = NSTextAlignmentRight;
    } else if (!self.cameraDotView.hidden) {
        self.idleClockLabel.frame = CGRectMake(leftPad, 0, availW, h);
        self.idleClockLabel.textAlignment = NSTextAlignmentLeft;
    } else {
        self.idleClockLabel.frame = CGRectMake(self.statusDotView.hidden ? 8.0 : leftPad, 0,
                                               self.statusDotView.hidden ? MAX(24.0, w - 16.0) : availW, h);
        self.idleClockLabel.textAlignment = NSTextAlignmentCenter;
    }
    CGFloat fontSize = MAX(10.0, MIN(13.5, h * 0.52));
    self.idleClockLabel.font = KZRoundedClockFont(fontSize, UIFontWeightSemibold);

    // Compact music
    self.compactMusicView.frame = bounds;
    CGFloat artSide = MIN(h - 6.0, 21.0);
    self.compactArtworkView.frame = CGRectMake(7.0, (h - artSide) * 0.5, artSide, artSide);
    self.compactVisualizer.frame = CGRectMake(w - 28.0, (h - 14.0) * 0.5, 20.0, 14.0);

    // Expanded music
    self.expandedMusicView.frame = bounds;
    CGFloat expArt = MIN(50.0, h * 0.34);
    self.expandedArtworkView.frame = CGRectMake(16.0, 16.0, expArt, expArt);
    CGFloat textX = 16.0 + expArt + 12.0;
    CGFloat textW = MAX(40.0, w - textX - 46.0);
    self.expandedTitleLabel.frame = CGRectMake(textX, 18.0, textW, 19.0);
    self.expandedArtistLabel.frame = CGRectMake(textX, 37.0, textW, 16.0);
    self.routeBadgeLabel.frame = CGRectMake(textX, 53.0, textW, 13.0);
    self.expandedVisualizer.frame = CGRectMake(w - 40.0, 28.0, 22.0, 16.0);

    // Fluid full-width iOS 26 capsule progress bar with timestamps neatly below
    CGFloat barY = 74.0;
    self.progressBar.frame = CGRectMake(18.0, barY, MAX(80.0, w - 36.0), 18.0);
    self.elapsedLabel.frame = CGRectMake(18.0, barY + 15.0, 48.0, 13.0);
    self.remainingLabel.frame = CGRectMake(w - 66.0, barY + 15.0, 48.0, 13.0);

    CGFloat btnSize = 46.0;
    CGFloat btnY = h - btnSize - 6.0;
    CGFloat cx = w * 0.5;
    self.playPauseButton.frame = CGRectMake(cx - btnSize * 0.5, btnY, btnSize, btnSize);
    self.prevButton.frame = CGRectMake(cx - 72.0 - btnSize * 0.5, btnY, btnSize, btnSize);
    self.nextButton.frame = CGRectMake(cx + 72.0 - btnSize * 0.5, btnY, btnSize, btnSize);

    // Notice
    self.noticeView.frame = bounds;
    self.noticeIconView.frame = CGRectMake(11.0, (h - 17.0) * 0.5, 17.0, 17.0);
    self.noticeSubtitleLabel.frame = CGRectMake(w - 68.0, 0, 56.0, h);
    self.noticeTitleLabel.frame = CGRectMake(34.0, 0, MAX(40.0, w - 104.0), h);

    // Volume & Brightness
    self.volumeView.frame = bounds;
    self.volumeIconView.frame = CGRectMake(11.0, (h - 17.0) * 0.5, 17.0, 17.0);
    self.volumePercentLabel.frame = CGRectMake(w - 44.0, 0, 34.0, h);
    self.volumeProgressView.frame = CGRectMake(34.0, (h - 5.5) * 0.5, MAX(40.0, w - 82.0), 5.5);

    self.brightnessView.frame = bounds;
    self.brightnessIconView.frame = CGRectMake(11.0, (h - 17.0) * 0.5, 17.0, 17.0);
    self.brightnessPercentLabel.frame = CGRectMake(w - 44.0, 0, 34.0, h);
    self.brightnessProgressView.frame = CGRectMake(34.0, (h - 5.5) * 0.5, MAX(40.0, w - 82.0), 5.5);

    // Call (active)
    self.callView.frame = bounds;
    self.callIconView.frame = CGRectMake(12.0, (h - 17.0) * 0.5, 17.0, 17.0);
    self.callTimerLabel.frame = CGRectMake(w - 62.0, 0, 50.0, h);
    self.callNameLabel.frame = CGRectMake(35.0, 0, MAX(40.0, w - 99.0), h);

    // Incoming Call Banner
    self.incomingCallView.frame = bounds;
    CGFloat avSide = 42.0;
    self.incomingAvatarBadge.frame = CGRectMake(13.0, (h - avSide) * 0.5, avSide, avSide);
    self.incomingAvatarBadge.layer.cornerRadius = avSide * 0.5;
    self.incomingAvatarIcon.frame = CGRectMake(10.0, 10.0, avSide - 20.0, avSide - 20.0);

    CGFloat callBtn = 38.0;
    CGFloat ansX = w - callBtn - 13.0;
    CGFloat decX = ansX - callBtn - 10.0;
    self.incomingAnswerButton.frame = CGRectMake(ansX, (h - callBtn) * 0.5, callBtn, callBtn);
    self.incomingAnswerButton.layer.cornerRadius = callBtn * 0.5;
    self.incomingDeclineButton.frame = CGRectMake(decX, (h - callBtn) * 0.5, callBtn, callBtn);
    self.incomingDeclineButton.layer.cornerRadius = callBtn * 0.5;

    CGFloat callTextX = 13.0 + avSide + 11.0;
    CGFloat callTextW = MAX(40.0, decX - callTextX - 10.0);
    CGFloat midY = h * 0.5;
    self.incomingCallerLabel.frame = CGRectMake(callTextX, midY - 17.0, callTextW, 19.0);
    self.incomingSubtitleLabel.frame = CGRectMake(callTextX, midY + 2.0, callTextW, 15.0);

    // Flashlight panel
    self.flashlightView.frame = bounds;

    // Timer compact
    self.timerCompactView.frame = bounds;
    self.timerCompactIcon.frame = CGRectMake(10.0, (h - 15.0) * 0.5, 15.0, 15.0);
    self.timerCompactLabel.frame = CGRectMake(30.0, 0, w - 40.0, h);

    // Timer expanded: 4 clean non-overlapping bands inside 166pt card!
    self.timerExpandedView.frame = bounds;
    self.timerHeaderIcon.frame = CGRectMake(18.0, 22.0, 20.0, 20.0);
    self.timerTitleLabel.frame = CGRectMake(44.0, 21.0, 120.0, 22.0);
    self.timerBigLabel.frame = CGRectMake(w - 134.0, 14.0, 116.0, 34.0);
    self.timerProgressBar.frame = CGRectMake(18.0, 56.0, w - 36.0, 5.0);

    CGFloat halfCtrlW = (w - 36.0 - 10.0) * 0.5;
    self.timerPauseButton.frame = CGRectMake(18.0, 70.0, halfCtrlW, 34.0);
    self.timerCancelButton.frame = CGRectMake(18.0 + halfCtrlW + 10.0, 70.0, halfCtrlW, 34.0);

    self.timerPresetStack.frame = CGRectMake(18.0, 118.0, w - 36.0, 30.0);

    // Quick Actions (5 adaptive icon-only tiles)
    self.quickActionsView.frame = bounds;
    NSUInteger count = self.quickButtons.count;
    if (count > 0) {
        CGFloat padX = 10.0;
        CGFloat padY = 10.0;
        CGFloat gap = 7.0;
        CGFloat btnW = (w - padX * 2 - gap * (count - 1)) / (CGFloat)count;
        CGFloat btnH = h - padY * 2;
        CGFloat iconSide = MIN(23.0, MIN(btnW, btnH) - 14.0);
        for (NSUInteger i = 0; i < count; i++) {
            UIButton *btn = self.quickButtons[i];
            btn.frame = CGRectMake(padX + i * (btnW + gap), padY, btnW, btnH);
            btn.layer.cornerRadius = MIN(16.0, btnH * 0.42);
            if (i < self.quickIconViews.count) {
                self.quickIconViews[i].frame = CGRectMake((btnW - iconSide) * 0.5, (btnH - iconSide) * 0.5, iconSide, iconSide);
            }
        }
    }
}

#pragma mark - State Updates

- (void)updateClockText:(NSString *)text batteryPercent:(NSInteger)batteryPct charging:(BOOL)charging {
    self.idleClockLabel.text = text ?: @"";
    if (batteryPct >= 0) {
        self.idleBatteryLabel.text = [NSString stringWithFormat:@"%@%ld%%", charging ? @"⚡" : @"", (long)batteryPct];
        if (charging) {
            self.idleBatteryLabel.textColor = [UIColor systemGreenColor];
        } else if (batteryPct <= 20) {
            self.idleBatteryLabel.textColor = [UIColor systemRedColor];
        } else {
            self.idleBatteryLabel.textColor = self.primaryTextColor;
        }
    }
}

- (void)updateIndicatorsWithFlashlightOn:(BOOL)flashlightOn recording:(BOOL)recording {
    if (recording) {
        self.statusDotView.hidden = NO;
        self.statusDotView.backgroundColor = [UIColor systemRedColor];
    } else if (flashlightOn) {
        self.statusDotView.hidden = NO;
        self.statusDotView.backgroundColor = [UIColor colorWithRed:1.0 green:0.86 blue:0.35 alpha:1.0];
    } else {
        self.statusDotView.hidden = YES;
    }
}

- (void)updatePlayingStateOnly:(BOOL)isPlaying {
    self.isPlaying = isPlaying;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightSemibold];
    UIImage *pImg = [[UIImage systemImageNamed:(isPlaying ? @"pause.fill" : @"play.fill") withConfiguration:cfg] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    [self.playPauseButton setImage:pImg forState:UIControlStateNormal];
    BOOL visEnabled = [KZIslandPrefs sharedPrefs].visualizerEnabled;
    if (isPlaying && visEnabled) {
        [self.compactVisualizer startAnimating];
        [self.expandedVisualizer startAnimating];
    } else {
        [self.compactVisualizer stopAnimating];
        [self.expandedVisualizer stopAnimating];
    }
}

- (void)updateMediaTitle:(NSString *)title
                  artist:(NSString *)artist
                 artwork:(UIImage *)artwork
               isPlaying:(BOOL)isPlaying
                 elapsed:(NSTimeInterval)elapsed
                duration:(NSTimeInterval)duration
               routeName:(NSString *)routeName {
    self.currentDuration = duration;
    if (title.length > 0) {
        self.expandedTitleLabel.text = title;
        self.expandedArtistLabel.text = artist ?: @"";
    } else if (self.expandedTitleLabel.text.length == 0 || [self.expandedTitleLabel.text isEqualToString:@"KZIsland"]) {
        self.expandedTitleLabel.text = @"Đang phát";
        self.expandedArtistLabel.text = artist ?: @"";
    } else if (artist.length > 0) {
        self.expandedArtistLabel.text = artist;
    }
    self.routeBadgeLabel.text = routeName ?: @"";

    if (artwork) {
        self.compactArtworkView.image = artwork;
        self.expandedArtworkView.image = artwork;
        self.accentColor = KZDominantColorFromImage(artwork);
    } else {
        UIImage *placeholder = [UIImage systemImageNamed:@"music.note"];
        self.compactArtworkView.image = placeholder;
        self.expandedArtworkView.image = placeholder;
        self.accentColor = [UIColor colorWithRed:0.35 green:0.78 blue:1.0 alpha:1.0];
    }

    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];
    UIColor *tint = p.albumTintEnabled ? self.accentColor : self.primaryTextColor;
    self.compactVisualizer.barColor = tint;
    self.expandedVisualizer.barColor = tint;
    self.progressBar.fillColor = tint;

    BOOL visEnabled = p.visualizerEnabled;
    self.compactVisualizer.hidden = !visEnabled;
    self.expandedVisualizer.hidden = !visEnabled;

    if (p.visualStyle == KZIslandVisualStyleNeonGlow && self.currentMode != KZIslandModeFlashlightCard) {
        self.rimGradientLayer.colors = @[
            (id)[self.accentColor colorWithAlphaComponent:0.95].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.35].CGColor,
            (id)[self.accentColor colorWithAlphaComponent:0.45].CGColor,
            (id)[self.accentColor colorWithAlphaComponent:0.92].CGColor
        ];
    }

    [self updatePlayingStateOnly:isPlaying];
    [self updateProgressElapsed:elapsed duration:duration];
}

- (void)updateProgressElapsed:(NSTimeInterval)elapsed duration:(NSTimeInterval)duration {
    self.currentDuration = duration;
    if (self.isScrubbing) return;
    self.elapsedLabel.text = KZFormatDuration(elapsed);
    self.remainingLabel.text = [NSString stringWithFormat:@"-%@", KZFormatDuration(MAX(0, duration - elapsed))];
    [self.progressBar setProgress:((duration > 0.5) ? (float)MIN(1.0, MAX(0.0, elapsed / duration)) : 0.0f) animated:NO];
}

- (void)configureNoticeWithSymbol:(NSString *)symbolName
                            color:(UIColor *)tintColor
                            title:(NSString *)title
                         subtitle:(NSString *)subtitle {
    self.currentNoticeColor = tintColor ?: [UIColor whiteColor];
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold];
    self.noticeIconView.image = [UIImage systemImageNamed:symbolName withConfiguration:cfg];
    self.noticeIconView.tintColor = self.currentNoticeColor;
    self.noticeTitleLabel.text = title ?: @"";
    self.noticeSubtitleLabel.text = subtitle ?: @"";
    self.noticeSubtitleLabel.textColor = self.currentNoticeColor;
    if ([KZIslandPrefs sharedPrefs].visualStyle == KZIslandVisualStyleNeonGlow) {
        self.rimGradientLayer.colors = @[
            (id)[self.currentNoticeColor colorWithAlphaComponent:0.95].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.35].CGColor,
            (id)[self.currentNoticeColor colorWithAlphaComponent:0.45].CGColor,
            (id)[self.currentNoticeColor colorWithAlphaComponent:0.92].CGColor
        ];
    }
}

- (void)configureVolume:(float)volume muted:(BOOL)muted {
    float clamped = MAX(0.0f, MIN(1.0f, volume));
    NSString *sym = @"speaker.wave.2.fill";
    if (muted || clamped < 0.01f) sym = @"speaker.slash.fill";
    else if (clamped < 0.34f) sym = @"speaker.wave.1.fill";
    else if (clamped > 0.67f) sym = @"speaker.wave.3.fill";

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold];
    self.volumeIconView.image = [UIImage systemImageNamed:sym withConfiguration:cfg];
    UIColor *tint = (muted || clamped < 0.01f) ? [UIColor systemRedColor] : self.primaryTextColor;
    self.volumeIconView.tintColor = tint;
    self.volumeProgressView.progressTintColor = (muted || clamped < 0.01f) ? [UIColor systemRedColor] : self.accentColor;
    [self.volumeProgressView setProgress:clamped animated:YES];
    self.volumePercentLabel.text = [NSString stringWithFormat:@"%d%%", (int)llroundf(clamped * 100.0f)];
}

- (void)configureBrightness:(float)brightness {
    float clamped = MAX(0.0f, MIN(1.0f, brightness));
    [self.brightnessProgressView setProgress:clamped animated:YES];
    self.brightnessPercentLabel.text = [NSString stringWithFormat:@"%d%%", (int)llroundf(clamped * 100.0f)];
}

- (void)configureActiveCallWithName:(NSString *)name durationText:(NSString *)durationText {
    self.callNameLabel.text = name.length > 0 ? name : @"Cuộc gọi";
    self.callTimerLabel.text = durationText ?: @"";
}

- (void)configureIncomingCallWithName:(NSString *)name {
    self.incomingCallerLabel.text = name.length > 0 ? name : @"Cuộc gọi đến";
    self.incomingSubtitleLabel.text = @"Cuộc gọi đến";
}

- (void)configureFlashlightLevel:(NSUInteger)level animated:(BOOL)animated {
    [self.flashlightView updateWithLevel:level animated:animated];
}

- (void)configureTimerRemaining:(NSTimeInterval)remaining total:(NSTimeInterval)total paused:(BOOL)paused {
    NSString *formatted = KZFormatDuration(remaining);
    self.timerCompactLabel.text = formatted;
    self.timerBigLabel.text = formatted;
    float frac = (total > 0.5) ? (float)MIN(1.0, MAX(0.0, remaining / total)) : 0.0f;
    [self.timerProgressBar setProgress:frac animated:YES];
    [self.timerPauseButton setTitle:(paused ? @" Tiếp tục" : @" Tạm dừng") forState:UIControlStateNormal];
    [self.timerPauseButton setImage:[UIImage systemImageNamed:(paused ? @"play.fill" : @"pause.fill")] forState:UIControlStateNormal];
}

- (void)updateQuickActionStatesFlashlight:(BOOL)flashOn muted:(BOOL)muted timerRunning:(BOOL)timerRunning {
    self.qaFlashOn = flashOn;
    self.qaMuted = muted;
    self.qaTimerRunning = timerRunning;
    [self refreshQuickActionAppearance];
}

- (void)refreshQuickActionAppearance {
    if (self.quickButtons.count < 5 || self.quickIconViews.count < 5) return;

    BOOL light = self.isLightStyle;
    UIColor *inactiveBg = light ? [UIColor colorWithWhite:0.0 alpha:0.07] : [UIColor colorWithWhite:1.0 alpha:0.11];
    UIColor *inactiveBorder = light ? [UIColor colorWithWhite:0.0 alpha:0.11] : [UIColor colorWithWhite:1.0 alpha:0.18];
    UIColor *inactiveTint = light ? [UIColor colorWithWhite:0.10 alpha:0.95] : [UIColor whiteColor];

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightSemibold];

    for (NSUInteger i = 0; i < self.quickButtons.count; i++) {
        UIButton *btn = self.quickButtons[i];
        UIImageView *iv = self.quickIconViews[i];

        UIColor *bg = inactiveBg;
        UIColor *border = inactiveBorder;
        UIColor *tint = inactiveTint;

        if (i == 0) {
            UIImage *img = [[UIImage systemImageNamed:(self.qaFlashOn ? @"flashlight.on.fill" : @"flashlight.off.fill") withConfiguration:cfg] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
            iv.image = img;
            if (self.qaFlashOn) {
                bg = light ? [UIColor colorWithRed:0.96 green:0.72 blue:0.12 alpha:0.24] : [UIColor colorWithRed:1.0 green:0.86 blue:0.35 alpha:0.28];
                border = light ? [UIColor colorWithRed:0.82 green:0.56 blue:0.05 alpha:0.48] : [UIColor colorWithRed:1.0 green:0.88 blue:0.45 alpha:0.55];
                tint = light ? [UIColor colorWithRed:0.72 green:0.46 blue:0.0 alpha:1.0] : [UIColor colorWithRed:1.0 green:0.86 blue:0.35 alpha:1.0];
            }
        } else if (i == 1 && self.qaTimerRunning) {
            bg = light ? [UIColor colorWithRed:1.0 green:0.58 blue:0.0 alpha:0.20] : [UIColor colorWithRed:1.0 green:0.62 blue:0.04 alpha:0.28];
            border = light ? [UIColor colorWithRed:0.90 green:0.48 blue:0.0 alpha:0.45] : [UIColor colorWithRed:1.0 green:0.66 blue:0.15 alpha:0.55];
            tint = [UIColor systemOrangeColor];
        } else if (i == 2) {
            UIImage *img = [[UIImage systemImageNamed:(self.qaMuted ? @"bell.slash.fill" : @"bell.fill") withConfiguration:cfg] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
            iv.image = img;
            if (self.qaMuted) {
                bg = light ? [UIColor colorWithRed:1.0 green:0.23 blue:0.19 alpha:0.18] : [UIColor colorWithRed:1.0 green:0.27 blue:0.23 alpha:0.28];
                border = light ? [UIColor colorWithRed:0.90 green:0.20 blue:0.16 alpha:0.45] : [UIColor colorWithRed:1.0 green:0.35 blue:0.30 alpha:0.55];
                tint = [UIColor systemRedColor];
            }
        }

        btn.backgroundColor = bg;
        btn.layer.borderColor = border.CGColor;
        iv.tintColor = tint;
    }
}

- (void)transitionToMode:(KZIslandMode)mode animated:(BOOL)animated {
    NSDictionary<NSNumber *, UIView *> *map = @{
        @(KZIslandModeIdle): self.idleView,
        @(KZIslandModeCompactMusic): self.compactMusicView,
        @(KZIslandModeExpandedMusic): self.expandedMusicView,
        @(KZIslandModeNotice): self.noticeView,
        @(KZIslandModeVolumeHUD): self.volumeView,
        @(KZIslandModeBrightnessHUD): self.brightnessView,
        @(KZIslandModeActiveCall): self.callView,
        @(KZIslandModeIncomingCall): self.incomingCallView,
        @(KZIslandModeFlashlightCard): self.flashlightView,
        @(KZIslandModeTimerCompact): self.timerCompactView,
        @(KZIslandModeTimerExpanded): self.timerExpandedView,
        @(KZIslandModeQuickActions): self.quickActionsView,
    };

    UIView *target = map[@(mode)];
    if (self.currentMode == mode && target && !target.hidden && target.alpha >= 0.99) {
        [self updateCornerRadiusForCurrentMode];
        return;
    }

    self.currentMode = mode;

    if (animated) {
        target.hidden = NO;
        target.alpha = 0.0;
        [UIView animateWithDuration:0.24 delay:0.0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{
            for (NSNumber *key in map) {
                UIView *view = map[key];
                view.alpha = (key.integerValue == mode) ? 1.0 : 0.0;
            }
            [self applyVisualStyle];
            [self updateCornerRadiusForCurrentMode];
        } completion:^(BOOL finished) {
            for (NSNumber *key in map) {
                UIView *view = map[key];
                view.hidden = (key.integerValue != self.currentMode);
            }
        }];
    } else {
        for (NSNumber *key in map) {
            UIView *view = map[key];
            BOOL show = (key.integerValue == mode);
            view.alpha = show ? 1.0 : 0.0;
            view.hidden = !show;
        }
        [self applyVisualStyle];
        [self updateCornerRadiusForCurrentMode];
    }
}

#pragma mark - Controls & Delegates

- (void)handlePlayPauseTap {
    if ([self.delegate respondsToSelector:@selector(islandPillDidTapPlayPause)]) [self.delegate islandPillDidTapPlayPause];
}
- (void)handleNextTap {
    if ([self.delegate respondsToSelector:@selector(islandPillDidTapNext)]) [self.delegate islandPillDidTapNext];
}
- (void)handlePrevTap {
    if ([self.delegate respondsToSelector:@selector(islandPillDidTapPrevious)]) [self.delegate islandPillDidTapPrevious];
}
- (void)handleArtworkTap {
    if ([self.delegate respondsToSelector:@selector(islandPillDidTapArtwork)]) [self.delegate islandPillDidTapArtwork];
}
- (void)progressBarDidBeginScrubbing:(id)bar { self.isScrubbing = YES; }
- (void)progressBar:(id)bar didScrubToFraction:(float)fraction {
    if (self.currentDuration > 0.5) {
        NSTimeInterval preview = (double)fraction * self.currentDuration;
        self.elapsedLabel.text = KZFormatDuration(preview);
        self.remainingLabel.text = [NSString stringWithFormat:@"-%@", KZFormatDuration(MAX(0, self.currentDuration - preview))];
    }
}
- (void)progressBar:(id)bar didFinishScrubbingAtFraction:(float)fraction {
    self.isScrubbing = NO;
    if ([self.delegate respondsToSelector:@selector(islandPillDidSeekToFraction:)]) [self.delegate islandPillDidSeekToFraction:fraction];
}

- (void)handleVolumePan:(UIPanGestureRecognizer *)gr {
    CGPoint loc = [gr locationInView:self.volumeProgressView];
    CGFloat w = MAX(1.0, CGRectGetWidth(self.volumeProgressView.bounds));
    float frac = (float)MAX(0.0, MIN(1.0, loc.x / w));
    [self configureVolume:frac muted:(frac <= 0.005f)];
    if ([self.delegate respondsToSelector:@selector(islandPillDidDragVolumeTo:)]) [self.delegate islandPillDidDragVolumeTo:frac];
}

- (void)handleBrightnessPan:(UIPanGestureRecognizer *)gr {
    CGPoint loc = [gr locationInView:self.brightnessProgressView];
    CGFloat w = MAX(1.0, CGRectGetWidth(self.brightnessProgressView.bounds));
    float frac = (float)MAX(0.0, MIN(1.0, loc.x / w));
    [self configureBrightness:frac];
    if ([self.delegate respondsToSelector:@selector(islandPillDidDragBrightnessTo:)]) [self.delegate islandPillDidDragBrightnessTo:frac];
}

- (void)flashlightViewDidChangeBrightness:(float)brightness level:(NSUInteger)level {
    if ([self.delegate respondsToSelector:@selector(islandPillDidChangeFlashlightBrightness:level:)]) [self.delegate islandPillDidChangeFlashlightBrightness:brightness level:level];
}
- (void)flashlightViewDidTogglePower {
    if ([self.delegate respondsToSelector:@selector(islandPillDidToggleFlashlight)]) [self.delegate islandPillDidToggleFlashlight];
}
- (void)flashlightViewDidRequestPowerOff {
    if ([self.delegate respondsToSelector:@selector(islandPillDidRequestFlashlightOff)]) [self.delegate islandPillDidRequestFlashlightOff];
}
- (void)handleTimerPresetTap:(UIButton *)sender {
    if ([self.delegate respondsToSelector:@selector(islandPillDidStartQuickTimerSeconds:)]) [self.delegate islandPillDidStartQuickTimerSeconds:(NSTimeInterval)sender.tag];
}
- (void)handleTimerPauseTap {
    if ([self.delegate respondsToSelector:@selector(islandPillDidToggleTimerPause)]) [self.delegate islandPillDidToggleTimerPause];
}
- (void)handleTimerCancelTap {
    if ([self.delegate respondsToSelector:@selector(islandPillDidCancelTimer)]) [self.delegate islandPillDidCancelTimer];
}
- (void)handleQuickActionTap:(UIButton *)sender {
    if ([self.delegate respondsToSelector:@selector(islandPillDidTriggerQuickAction:)]) [self.delegate islandPillDidTriggerQuickAction:sender.tag];
}
- (void)handleAnswerCallTap {
    if ([self.delegate respondsToSelector:@selector(islandPillDidAnswerCall)]) [self.delegate islandPillDidAnswerCall];
}
- (void)handleDeclineCallTap {
    if ([self.delegate respondsToSelector:@selector(islandPillDidDeclineCall)]) [self.delegate islandPillDidDeclineCall];
}

@end
