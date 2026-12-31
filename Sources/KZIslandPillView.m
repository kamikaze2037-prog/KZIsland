#import "KZIslandPillView.h"
#import "KZIslandPrefs.h"
#import "KZIslandAudioVisualizer.h"

static UIColor *KZDominantColorFromImage(UIImage *image) {
    if (!image || !image.CGImage) {
        return [UIColor colorWithRed:0.35 green:0.78 blue:1.0 alpha:1.0];
    }
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    unsigned char pixel[4] = {0, 0, 0, 0};
    CGContextRef ctx = CGBitmapContextCreate(pixel, 1, 1, 8, 4, colorSpace,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(colorSpace);
    if (!ctx) {
        return [UIColor colorWithRed:0.35 green:0.78 blue:1.0 alpha:1.0];
    }
    CGContextSetInterpolationQuality(ctx, kCGInterpolationMedium);
    CGContextDrawImage(ctx, CGRectMake(0, 0, 1, 1), image.CGImage);
    CGContextRelease(ctx);

    CGFloat r = pixel[0] / 255.0;
    CGFloat g = pixel[1] / 255.0;
    CGFloat b = pixel[2] / 255.0;

    // Ensure color stays vibrant enough on pure black pill
    CGFloat h = 0, s = 0, v = 0, a = 1;
    UIColor *raw = [UIColor colorWithRed:r green:g blue:b alpha:1.0];
    if ([raw getHue:&h saturation:&s brightness:&v alpha:&a]) {
        if (s < 0.25) s = 0.25;
        if (v < 0.72) v = 0.85;
        return [UIColor colorWithHue:h saturation:s brightness:v alpha:1.0];
    }
    return [UIColor whiteColor];
}

static NSString *KZFormatDuration(NSTimeInterval seconds) {
    if (!isfinite(seconds) || seconds < 0) seconds = 0;
    NSInteger total = (NSInteger)floor(seconds);
    NSInteger mins = total / 60;
    NSInteger secs = total % 60;
    return [NSString stringWithFormat:@"%ld:%02ld", (long)mins, (long)secs];
}

@interface KZIslandPillView ()

@property (nonatomic, assign) KZIslandMode currentMode;

@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UIView *solidBackgroundView;
@property (nonatomic, strong) UIView *contentContainer;

// Idle
@property (nonatomic, strong) UIView *idleView;
@property (nonatomic, strong) UILabel *idleClockLabel;
@property (nonatomic, strong) UIView *cameraDotView;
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
@property (nonatomic, strong) KZIslandAudioVisualizer *expandedVisualizer;
@property (nonatomic, strong) UISlider *progressSlider;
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

// Volume HUD pill
@property (nonatomic, strong) UIView *volumeView;
@property (nonatomic, strong) UIImageView *volumeIconView;
@property (nonatomic, strong) UIProgressView *volumeProgressView;
@property (nonatomic, strong) UILabel *volumePercentLabel;

// Notification Peek pill
@property (nonatomic, strong) UIView *notificationView;
@property (nonatomic, strong) UIImageView *notifIconView;
@property (nonatomic, strong) UILabel *notifTitleLabel;
@property (nonatomic, strong) UILabel *notifBodyLabel;

// Call pill
@property (nonatomic, strong) UIView *callView;
@property (nonatomic, strong) UIImageView *callIconView;
@property (nonatomic, strong) UILabel *callNameLabel;
@property (nonatomic, strong) UILabel *callTimerLabel;

@property (nonatomic, strong) UIColor *accentColor;
@property (nonatomic, assign) BOOL isPlaying;
@property (nonatomic, assign) BOOL isScrubbing;
@property (nonatomic, assign) NSTimeInterval currentDuration;
@property (nonatomic, assign) BOOL flashlightOn;
@property (nonatomic, assign) BOOL screenRecording;

@end

@implementation KZIslandPillView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _currentMode = KZIslandModeIdle;
        _accentColor = [UIColor colorWithRed:0.35 green:0.78 blue:1.0 alpha:1.0];

        self.clipsToBounds = YES;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.masksToBounds = YES;

        [self setupBackgrounds];
        [self setupIdleView];
        [self setupCompactMusicView];
        [self setupExpandedMusicView];
        [self setupNoticeView];
        [self setupVolumeView];
        [self setupNotificationView];
        [self setupCallView];

        [self applyPreferencesAnimated:NO];
        [self transitionToMode:KZIslandModeIdle animated:NO];
    }
    return self;
}

- (void)setupBackgrounds {
    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark];
    self.blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
    self.blurView.userInteractionEnabled = NO;
    [self addSubview:self.blurView];

    self.solidBackgroundView = [[UIView alloc] init];
    self.solidBackgroundView.backgroundColor = [UIColor blackColor];
    self.solidBackgroundView.userInteractionEnabled = NO;
    [self addSubview:self.solidBackgroundView];

    self.contentContainer = [[UIView alloc] init];
    self.contentContainer.backgroundColor = [UIColor clearColor];
    [self addSubview:self.contentContainer];
}

- (void)setupIdleView {
    self.idleView = [[UIView alloc] init];
    [self.contentContainer addSubview:self.idleView];

    self.idleClockLabel = [[UILabel alloc] init];
    self.idleClockLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightSemibold];
    self.idleClockLabel.textColor = [UIColor whiteColor];
    self.idleClockLabel.textAlignment = NSTextAlignmentCenter;
    self.idleClockLabel.text = @"00:00";
    [self.idleView addSubview:self.idleClockLabel];

    self.cameraDotView = [[UIView alloc] init];
    self.cameraDotView.backgroundColor = [UIColor colorWithWhite:0.14 alpha:1.0];
    self.cameraDotView.layer.borderColor = [UIColor colorWithWhite:0.28 alpha:0.65].CGColor;
    self.cameraDotView.layer.borderWidth = 0.8;
    [self.idleView addSubview:self.cameraDotView];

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
    self.compactArtworkView.layer.cornerRadius = 5.0;
    self.compactArtworkView.layer.cornerCurve = kCACornerCurveContinuous;
    self.compactArtworkView.backgroundColor = [UIColor colorWithWhite:0.18 alpha:1.0];
    self.compactArtworkView.image = [UIImage systemImageNamed:@"music.note"];
    self.compactArtworkView.tintColor = [UIColor colorWithWhite:0.85 alpha:1.0];
    [self.compactMusicView addSubview:self.compactArtworkView];

    self.compactVisualizer = [[KZIslandAudioVisualizer alloc] initWithFrame:CGRectMake(0, 0, 22, 16)];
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
    UITapGestureRecognizer *artTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleArtworkTap)];
    [self.expandedArtworkView addGestureRecognizer:artTap];
    [self.expandedMusicView addSubview:self.expandedArtworkView];

    self.expandedTitleLabel = [[UILabel alloc] init];
    self.expandedTitleLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold];
    self.expandedTitleLabel.textColor = [UIColor whiteColor];
    self.expandedTitleLabel.text = @"KZIsland";
    [self.expandedMusicView addSubview:self.expandedTitleLabel];

    self.expandedArtistLabel = [[UILabel alloc] init];
    self.expandedArtistLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
    self.expandedArtistLabel.textColor = [UIColor colorWithWhite:0.72 alpha:1.0];
    self.expandedArtistLabel.text = @"";
    [self.expandedMusicView addSubview:self.expandedArtistLabel];

    self.expandedVisualizer = [[KZIslandAudioVisualizer alloc] initWithFrame:CGRectMake(0, 0, 26, 20)];
    [self.expandedMusicView addSubview:self.expandedVisualizer];

    self.elapsedLabel = [[UILabel alloc] init];
    self.elapsedLabel.font = [UIFont monospacedDigitSystemFontOfSize:10.5 weight:UIFontWeightMedium];
    self.elapsedLabel.textColor = [UIColor colorWithWhite:0.68 alpha:1.0];
    self.elapsedLabel.text = @"0:00";
    [self.expandedMusicView addSubview:self.elapsedLabel];

    self.remainingLabel = [[UILabel alloc] init];
    self.remainingLabel.font = [UIFont monospacedDigitSystemFontOfSize:10.5 weight:UIFontWeightMedium];
    self.remainingLabel.textColor = [UIColor colorWithWhite:0.68 alpha:1.0];
    self.remainingLabel.textAlignment = NSTextAlignmentRight;
    self.remainingLabel.text = @"-0:00";
    [self.expandedMusicView addSubview:self.remainingLabel];

    self.progressSlider = [[UISlider alloc] init];
    self.progressSlider.minimumValue = 0.0;
    self.progressSlider.maximumValue = 1.0;
    self.progressSlider.value = 0.0;
    self.progressSlider.minimumTrackTintColor = [UIColor whiteColor];
    self.progressSlider.maximumTrackTintColor = [UIColor colorWithWhite:1.0 alpha:0.22];
    UIImage *thumb = [UIImage systemImageNamed:@"circle.fill"
                             withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:9]];
    [self.progressSlider setThumbImage:thumb forState:UIControlStateNormal];
    self.progressSlider.tintColor = [UIColor whiteColor];
    [self.progressSlider addTarget:self action:@selector(sliderTouchDown) forControlEvents:UIControlEventTouchDown];
    [self.progressSlider addTarget:self action:@selector(sliderTouchUp) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [self.expandedMusicView addSubview:self.progressSlider];

    self.prevButton = [self makeControlButton:@"backward.fill" pointSize:19 action:@selector(handlePrevTap)];
    self.playPauseButton = [self makeControlButton:@"play.fill" pointSize:24 action:@selector(handlePlayPauseTap)];
    self.nextButton = [self makeControlButton:@"forward.fill" pointSize:19 action:@selector(handleNextTap)];
    [self.expandedMusicView addSubview:self.prevButton];
    [self.expandedMusicView addSubview:self.playPauseButton];
    [self.expandedMusicView addSubview:self.nextButton];
}

- (UIButton *)makeControlButton:(NSString *)symbolName pointSize:(CGFloat)size action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold];
    [btn setImage:[UIImage systemImageNamed:symbolName withConfiguration:cfg] forState:UIControlStateNormal];
    btn.tintColor = [UIColor whiteColor];
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (void)setupNoticeView {
    self.noticeView = [[UIView alloc] init];
    [self.contentContainer addSubview:self.noticeView];

    self.noticeIconView = [[UIImageView alloc] init];
    self.noticeIconView.contentMode = UIViewContentModeScaleAspectFit;
    self.noticeIconView.tintColor = [UIColor whiteColor];
    [self.noticeView addSubview:self.noticeIconView];

    self.noticeTitleLabel = [[UILabel alloc] init];
    self.noticeTitleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
    self.noticeTitleLabel.textColor = [UIColor whiteColor];
    self.noticeTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.noticeView addSubview:self.noticeTitleLabel];

    self.noticeSubtitleLabel = [[UILabel alloc] init];
    self.noticeSubtitleLabel.font = [UIFont monospacedDigitSystemFontOfSize:12.5 weight:UIFontWeightSemibold];
    self.noticeSubtitleLabel.textColor = [UIColor colorWithWhite:0.85 alpha:1.0];
    self.noticeSubtitleLabel.textAlignment = NSTextAlignmentRight;
    [self.noticeView addSubview:self.noticeSubtitleLabel];
}

- (void)setupVolumeView {
    self.volumeView = [[UIView alloc] init];
    [self.contentContainer addSubview:self.volumeView];

    self.volumeIconView = [[UIImageView alloc] init];
    self.volumeIconView.contentMode = UIViewContentModeScaleAspectFit;
    self.volumeIconView.tintColor = [UIColor whiteColor];
    [self.volumeView addSubview:self.volumeIconView];

    self.volumeProgressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.volumeProgressView.trackTintColor = [UIColor colorWithWhite:1.0 alpha:0.22];
    self.volumeProgressView.progressTintColor = [UIColor whiteColor];
    self.volumeProgressView.layer.cornerRadius = 2.5;
    self.volumeProgressView.clipsToBounds = YES;
    [self.volumeView addSubview:self.volumeProgressView];

    self.volumePercentLabel = [[UILabel alloc] init];
    self.volumePercentLabel.font = [UIFont monospacedDigitSystemFontOfSize:11.5 weight:UIFontWeightSemibold];
    self.volumePercentLabel.textColor = [UIColor colorWithWhite:0.88 alpha:1.0];
    self.volumePercentLabel.textAlignment = NSTextAlignmentRight;
    [self.volumeView addSubview:self.volumePercentLabel];
}

- (void)setupNotificationView {
    self.notificationView = [[UIView alloc] init];
    [self.contentContainer addSubview:self.notificationView];

    self.notifIconView = [[UIImageView alloc] init];
    self.notifIconView.contentMode = UIViewContentModeScaleAspectFill;
    self.notifIconView.clipsToBounds = YES;
    self.notifIconView.layer.cornerRadius = 9.0;
    self.notifIconView.layer.cornerCurve = kCACornerCurveContinuous;
    self.notifIconView.backgroundColor = [UIColor colorWithWhite:0.2 alpha:1.0];
    [self.notificationView addSubview:self.notifIconView];

    self.notifTitleLabel = [[UILabel alloc] init];
    self.notifTitleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    self.notifTitleLabel.textColor = [UIColor whiteColor];
    self.notifTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.notificationView addSubview:self.notifTitleLabel];

    self.notifBodyLabel = [[UILabel alloc] init];
    self.notifBodyLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];
    self.notifBodyLabel.textColor = [UIColor colorWithWhite:0.78 alpha:1.0];
    self.notifBodyLabel.numberOfLines = 2;
    self.notifBodyLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.notificationView addSubview:self.notifBodyLabel];
}

- (void)setupCallView {
    self.callView = [[UIView alloc] init];
    [self.contentContainer addSubview:self.callView];

    self.callIconView = [[UIImageView alloc] init];
    self.callIconView.contentMode = UIViewContentModeScaleAspectFit;
    self.callIconView.image = [UIImage systemImageNamed:@"phone.fill"];
    self.callIconView.tintColor = [UIColor systemGreenColor];
    [self.callView addSubview:self.callIconView];

    self.callNameLabel = [[UILabel alloc] init];
    self.callNameLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
    self.callNameLabel.textColor = [UIColor whiteColor];
    self.callNameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.callView addSubview:self.callNameLabel];

    self.callTimerLabel = [[UILabel alloc] init];
    self.callTimerLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold];
    self.callTimerLabel.textColor = [UIColor systemGreenColor];
    self.callTimerLabel.textAlignment = NSTextAlignmentRight;
    [self.callView addSubview:self.callTimerLabel];
}

#pragma mark - Sizing

- (CGSize)desiredSizeForMode:(KZIslandMode)mode containerWidth:(CGFloat)containerWidth {
    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];
    CGFloat maxW = MAX(220.0, containerWidth - 20.0);

    switch (mode) {
        case KZIslandModeIdle:
            return CGSizeMake(MIN(maxW, p.pillWidth), p.pillHeight);
        case KZIslandModeCompactMusic:
            return CGSizeMake(MIN(maxW, MAX(176.0, p.pillWidth + 56.0)), MAX(30.0, p.pillHeight + 2.0));
        case KZIslandModeExpandedMusic:
            return CGSizeMake(MIN(maxW, 344.0), 152.0);
        case KZIslandModeNotice:
            return CGSizeMake(MIN(maxW, 236.0), 34.0);
        case KZIslandModeVolumeHUD:
            return CGSizeMake(MIN(maxW, 224.0), 34.0);
        case KZIslandModeNotificationPeek:
            return CGSizeMake(MIN(maxW, 344.0), 68.0);
        case KZIslandModeActiveCall:
            return CGSizeMake(MIN(maxW, 232.0), 34.0);
    }
}

#pragma mark - Preferences

- (void)applyPreferencesAnimated:(BOOL)animated {
    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];

    void (^applyBlock)(void) = ^{
        self.blurView.hidden = !p.useBlur;
        self.solidBackgroundView.hidden = p.useBlur;
        self.solidBackgroundView.alpha = p.backgroundAlpha;

        if (p.showSubtleBorder) {
            self.layer.borderWidth = 0.6;
            self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
        } else {
            self.layer.borderWidth = 0.0;
        }

        BOOL showClock = (p.idleStyle == KZIslandIdleStyleMiniClock);
        self.idleClockLabel.hidden = !showClock;
        self.cameraDotView.hidden = showClock;

        if (p.albumTintEnabled) {
            self.compactVisualizer.barColor = self.accentColor;
            self.expandedVisualizer.barColor = self.accentColor;
            self.progressSlider.minimumTrackTintColor = self.accentColor;
        } else {
            self.compactVisualizer.barColor = [UIColor whiteColor];
            self.expandedVisualizer.barColor = [UIColor whiteColor];
            self.progressSlider.minimumTrackTintColor = [UIColor whiteColor];
        }

        [self updateCornerRadiusForCurrentMode];
    };

    if (animated) {
        [UIView animateWithDuration:0.25 animations:applyBlock];
    } else {
        applyBlock();
    }
}

- (void)updateCornerRadiusForCurrentMode {
    KZIslandPrefs *p = [KZIslandPrefs sharedPrefs];
    if (self.currentMode == KZIslandModeExpandedMusic) {
        self.layer.cornerRadius = 32.0;
    } else if (self.currentMode == KZIslandModeNotificationPeek) {
        self.layer.cornerRadius = 24.0;
    } else if (self.currentMode == KZIslandModeIdle) {
        self.layer.cornerRadius = p.cornerRadius;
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

    // Idle
    self.idleView.frame = bounds;
    self.idleClockLabel.frame = CGRectInset(bounds, 10, 0);
    CGFloat camSize = 10.0;
    self.cameraDotView.frame = CGRectMake(w - camSize - 11.0, (h - camSize) * 0.5, camSize, camSize);
    self.cameraDotView.layer.cornerRadius = camSize * 0.5;
    CGFloat dotSize = 6.5;
    self.statusDotView.frame = CGRectMake(11.0, (h - dotSize) * 0.5, dotSize, dotSize);
    self.statusDotView.layer.cornerRadius = dotSize * 0.5;

    // Compact music
    self.compactMusicView.frame = bounds;
    CGFloat artSide = MIN(h - 8.0, 22.0);
    self.compactArtworkView.frame = CGRectMake(9.0, (h - artSide) * 0.5, artSide, artSide);
    self.compactVisualizer.frame = CGRectMake(w - 31.0, (h - 16.0) * 0.5, 21.0, 16.0);

    // Expanded music
    self.expandedMusicView.frame = bounds;
    CGFloat expArt = 50.0;
    self.expandedArtworkView.frame = CGRectMake(18.0, 18.0, expArt, expArt);
    CGFloat textX = 18.0 + expArt + 12.0;
    CGFloat textW = MAX(40.0, w - textX - 48.0);
    self.expandedTitleLabel.frame = CGRectMake(textX, 23.0, textW, 20.0);
    self.expandedArtistLabel.frame = CGRectMake(textX, 43.0, textW, 16.0);
    self.expandedVisualizer.frame = CGRectMake(w - 44.0, 32.0, 24.0, 18.0);

    CGFloat sliderY = 82.0;
    self.elapsedLabel.frame = CGRectMake(18.0, sliderY - 2.0, 38.0, 16.0);
    self.remainingLabel.frame = CGRectMake(w - 56.0, sliderY - 2.0, 38.0, 16.0);
    self.progressSlider.frame = CGRectMake(58.0, sliderY - 8.0, MAX(60.0, w - 116.0), 28.0);

    CGFloat btnY = 104.0;
    CGFloat btnSize = 40.0;
    CGFloat centerX = w * 0.5;
    self.playPauseButton.frame = CGRectMake(centerX - btnSize * 0.5, btnY, btnSize, btnSize);
    self.prevButton.frame = CGRectMake(centerX - 68.0 - btnSize * 0.5, btnY, btnSize, btnSize);
    self.nextButton.frame = CGRectMake(centerX + 68.0 - btnSize * 0.5, btnY, btnSize, btnSize);

    // Notice
    self.noticeView.frame = bounds;
    self.noticeIconView.frame = CGRectMake(12.0, (h - 19.0) * 0.5, 19.0, 19.0);
    self.noticeSubtitleLabel.frame = CGRectMake(w - 72.0, 0, 60.0, h);
    self.noticeTitleLabel.frame = CGRectMake(38.0, 0, MAX(40.0, w - 112.0), h);

    // Volume
    self.volumeView.frame = bounds;
    self.volumeIconView.frame = CGRectMake(12.0, (h - 18.0) * 0.5, 18.0, 18.0);
    self.volumePercentLabel.frame = CGRectMake(w - 46.0, 0, 34.0, h);
    self.volumeProgressView.frame = CGRectMake(37.0, (h - 5.0) * 0.5, MAX(40.0, w - 88.0), 5.0);

    // Notification peek
    self.notificationView.frame = bounds;
    CGFloat nIcon = 38.0;
    self.notifIconView.frame = CGRectMake(15.0, (h - nIcon) * 0.5, nIcon, nIcon);
    self.notifTitleLabel.frame = CGRectMake(63.0, 12.0, MAX(60.0, w - 79.0), 17.0);
    self.notifBodyLabel.frame = CGRectMake(63.0, 29.0, MAX(60.0, w - 79.0), 30.0);

    // Call
    self.callView.frame = bounds;
    self.callIconView.frame = CGRectMake(13.0, (h - 18.0) * 0.5, 18.0, 18.0);
    self.callTimerLabel.frame = CGRectMake(w - 64.0, 0, 52.0, h);
    self.callNameLabel.frame = CGRectMake(38.0, 0, MAX(40.0, w - 104.0), h);

    [self updateCornerRadiusForCurrentMode];
}

#pragma mark - State Updates

- (void)updateClockText:(NSString *)text {
    self.idleClockLabel.text = text ?: @"";
}

- (void)updateIndicatorsWithFlashlightOn:(BOOL)flashlightOn recording:(BOOL)recording {
    self.flashlightOn = flashlightOn;
    self.screenRecording = recording;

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

- (void)updateMediaTitle:(NSString *)title
                  artist:(NSString *)artist
                 artwork:(UIImage *)artwork
               isPlaying:(BOOL)isPlaying
                 elapsed:(NSTimeInterval)elapsed
                duration:(NSTimeInterval)duration {
    self.isPlaying = isPlaying;
    self.currentDuration = duration;

    self.expandedTitleLabel.text = (title.length > 0) ? title : @"Đang phát";
    self.expandedArtistLabel.text = artist ?: @"";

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

    BOOL useTint = [KZIslandPrefs sharedPrefs].albumTintEnabled;
    UIColor *tint = useTint ? self.accentColor : [UIColor whiteColor];
    self.compactVisualizer.barColor = tint;
    self.expandedVisualizer.barColor = tint;
    self.progressSlider.minimumTrackTintColor = tint;

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightSemibold];
    NSString *playIcon = isPlaying ? @"pause.fill" : @"play.fill";
    [self.playPauseButton setImage:[UIImage systemImageNamed:playIcon withConfiguration:cfg] forState:UIControlStateNormal];

    BOOL visEnabled = [KZIslandPrefs sharedPrefs].visualizerEnabled;
    self.compactVisualizer.hidden = !visEnabled;
    self.expandedVisualizer.hidden = !visEnabled;

    if (isPlaying && visEnabled) {
        [self.compactVisualizer startAnimating];
        [self.expandedVisualizer startAnimating];
    } else {
        [self.compactVisualizer stopAnimating];
        [self.expandedVisualizer stopAnimating];
    }

    [self updateProgressElapsed:elapsed duration:duration];
}

- (void)updateProgressElapsed:(NSTimeInterval)elapsed duration:(NSTimeInterval)duration {
    self.currentDuration = duration;
    if (self.isScrubbing) return;

    self.elapsedLabel.text = KZFormatDuration(elapsed);
    NSTimeInterval rem = MAX(0, duration - elapsed);
    self.remainingLabel.text = [NSString stringWithFormat:@"-%@", KZFormatDuration(rem)];
    if (duration > 0.5) {
        self.progressSlider.value = (float)MIN(1.0, MAX(0.0, elapsed / duration));
    } else {
        self.progressSlider.value = 0.0;
    }
}

- (void)configureNoticeWithSymbol:(NSString *)symbolName
                            color:(UIColor *)tintColor
                            title:(NSString *)title
                         subtitle:(NSString *)subtitle {
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
    self.noticeIconView.image = [UIImage systemImageNamed:symbolName withConfiguration:cfg];
    self.noticeIconView.tintColor = tintColor ?: [UIColor whiteColor];
    self.noticeTitleLabel.text = title ?: @"";
    self.noticeSubtitleLabel.text = subtitle ?: @"";
    self.noticeSubtitleLabel.textColor = tintColor ?: [UIColor colorWithWhite:0.85 alpha:1.0];
}

- (void)configureVolume:(float)volume muted:(BOOL)muted {
    float clamped = MAX(0.0f, MIN(1.0f, volume));
    NSString *sym = @"speaker.wave.2.fill";
    if (muted || clamped < 0.01f) {
        sym = @"speaker.slash.fill";
    } else if (clamped < 0.34f) {
        sym = @"speaker.wave.1.fill";
    } else if (clamped > 0.67f) {
        sym = @"speaker.wave.3.fill";
    }
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold];
    self.volumeIconView.image = [UIImage systemImageNamed:sym withConfiguration:cfg];
    self.volumeIconView.tintColor = (muted || clamped < 0.01f) ? [UIColor systemRedColor] : [UIColor whiteColor];
    self.volumeProgressView.progressTintColor = (muted || clamped < 0.01f) ? [UIColor systemRedColor] : [UIColor whiteColor];
    [self.volumeProgressView setProgress:clamped animated:YES];
    self.volumePercentLabel.text = [NSString stringWithFormat:@"%d%%", (int)llroundf(clamped * 100.0f)];
}

- (void)configureNotificationWithAppIcon:(UIImage *)icon
                                   title:(NSString *)title
                                    body:(NSString *)body {
    self.notifIconView.image = icon ?: [UIImage systemImageNamed:@"bell.badge.fill"];
    self.notifIconView.tintColor = [UIColor whiteColor];
    self.notifTitleLabel.text = title ?: @"Thông báo";
    self.notifBodyLabel.text = body ?: @"";
}

- (void)configureActiveCallWithName:(NSString *)name durationText:(NSString *)durationText {
    self.callNameLabel.text = name.length > 0 ? name : @"Cuộc gọi";
    self.callTimerLabel.text = durationText ?: @"";
}

- (void)transitionToMode:(KZIslandMode)mode animated:(BOOL)animated {
    self.currentMode = mode;

    NSDictionary<NSNumber *, UIView *> *map = @{
        @(KZIslandModeIdle): self.idleView,
        @(KZIslandModeCompactMusic): self.compactMusicView,
        @(KZIslandModeExpandedMusic): self.expandedMusicView,
        @(KZIslandModeNotice): self.noticeView,
        @(KZIslandModeVolumeHUD): self.volumeView,
        @(KZIslandModeNotificationPeek): self.notificationView,
        @(KZIslandModeActiveCall): self.callView,
    };

    void (^applyVisibility)(void) = ^{
        for (NSNumber *key in map) {
            UIView *view = map[key];
            BOOL show = (key.integerValue == mode);
            view.alpha = show ? 1.0 : 0.0;
            view.hidden = !show;
        }
        [self updateCornerRadiusForCurrentMode];
    };

    if (animated) {
        // Unhide target before fading in
        UIView *target = map[@(mode)];
        target.hidden = NO;
        target.alpha = 0.0;
        [UIView animateWithDuration:0.22 delay:0.0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction animations:^{
            for (NSNumber *key in map) {
                UIView *view = map[key];
                view.alpha = (key.integerValue == mode) ? 1.0 : 0.0;
            }
            [self updateCornerRadiusForCurrentMode];
        } completion:^(BOOL finished) {
            for (NSNumber *key in map) {
                UIView *view = map[key];
                view.hidden = (key.integerValue != self.currentMode);
            }
        }];
    } else {
        applyVisibility();
    }
}

#pragma mark - Actions

- (void)handlePlayPauseTap {
    if ([self.delegate respondsToSelector:@selector(islandPillDidTapPlayPause)]) {
        [self.delegate islandPillDidTapPlayPause];
    }
}

- (void)handleNextTap {
    if ([self.delegate respondsToSelector:@selector(islandPillDidTapNext)]) {
        [self.delegate islandPillDidTapNext];
    }
}

- (void)handlePrevTap {
    if ([self.delegate respondsToSelector:@selector(islandPillDidTapPrevious)]) {
        [self.delegate islandPillDidTapPrevious];
    }
}

- (void)handleArtworkTap {
    if ([self.delegate respondsToSelector:@selector(islandPillDidTapArtwork)]) {
        [self.delegate islandPillDidTapArtwork];
    }
}

- (void)sliderTouchDown {
    self.isScrubbing = YES;
}

- (void)sliderTouchUp {
    self.isScrubbing = NO;
    if ([self.delegate respondsToSelector:@selector(islandPillDidSeekToFraction:)]) {
        [self.delegate islandPillDidSeekToFraction:self.progressSlider.value];
    }
}

@end
