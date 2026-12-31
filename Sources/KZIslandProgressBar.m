#import "KZIslandProgressBar.h"

@interface KZIslandProgressBar ()
@property (nonatomic, strong) UIView *trackView;
@property (nonatomic, strong) UIView *fillView;
@property (nonatomic, assign) BOOL scrubbing;
@property (nonatomic, assign) CGFloat currentBarHeight;
@end

@implementation KZIslandProgressBar

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = YES;
        self.exclusiveTouch = YES;

        _progress = 0.0f;
        _currentBarHeight = 5.0;
        _trackColor = [UIColor colorWithWhite:1.0 alpha:0.20];
        _fillColor = [UIColor whiteColor];

        _trackView = [[UIView alloc] init];
        _trackView.backgroundColor = _trackColor;
        _trackView.userInteractionEnabled = NO;
        _trackView.clipsToBounds = YES;
        _trackView.layer.cornerCurve = kCACornerCurveContinuous;
        [self addSubview:_trackView];

        _fillView = [[UIView alloc] init];
        _fillView.backgroundColor = _fillColor;
        _fillView.userInteractionEnabled = NO;
        _fillView.layer.cornerCurve = kCACornerCurveContinuous;
        [_trackView addSubview:_fillView];
    }
    return self;
}

- (void)setTrackColor:(UIColor *)trackColor {
    _trackColor = trackColor ?: [UIColor colorWithWhite:1.0 alpha:0.20];
    self.trackView.backgroundColor = _trackColor;
}

- (void)setFillColor:(UIColor *)fillColor {
    _fillColor = fillColor ?: [UIColor whiteColor];
    self.fillView.backgroundColor = _fillColor;
}

- (void)setProgress:(float)progress {
    [self setProgress:progress animated:NO];
}

- (void)setProgress:(float)progress animated:(BOOL)animated {
    _progress = MAX(0.0f, MIN(1.0f, progress));
    if (animated) {
        [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction animations:^{
            [self updateBarFrames];
        } completion:nil];
    } else {
        [self updateBarFrames];
    }
}

- (void)updateBarFrames {
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat h = CGRectGetHeight(self.bounds);
    if (w <= 0 || h <= 0) return;

    CGFloat barH = self.currentBarHeight;
    CGFloat y = (h - barH) * 0.5;
    self.trackView.frame = CGRectMake(0, y, w, barH);
    self.trackView.layer.cornerRadius = barH * 0.5;

    CGFloat fillW = MAX(barH * 0.5, w * _progress);
    if (_progress <= 0.001f) fillW = 0.0;
    self.fillView.frame = CGRectMake(0, 0, MIN(w, fillW), barH);
    self.fillView.layer.cornerRadius = barH * 0.5;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self updateBarFrames];
}

- (void)animateExpanded:(BOOL)expanded {
    self.currentBarHeight = expanded ? 10.0 : 5.0;
    [UIView animateWithDuration:0.26
                          delay:0
         usingSpringWithDamping:0.75
          initialSpringVelocity:0.6
                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{
        [self updateBarFrames];
    } completion:nil];
}

- (float)fractionForTouch:(UITouch *)touch {
    CGPoint p = [touch locationInView:self];
    CGFloat w = MAX(1.0, CGRectGetWidth(self.bounds));
    return (float)MAX(0.0, MIN(1.0, p.x / w));
}

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    self.scrubbing = YES;
    _progress = [self fractionForTouch:touch];
    [self animateExpanded:YES];
    if ([self.delegate respondsToSelector:@selector(progressBarDidBeginScrubbing:)]) {
        [self.delegate progressBarDidBeginScrubbing:self];
    }
    if ([self.delegate respondsToSelector:@selector(progressBar:didScrubToFraction:)]) {
        [self.delegate progressBar:self didScrubToFraction:_progress];
    }
    return YES;
}

- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    _progress = [self fractionForTouch:touch];
    [self updateBarFrames];
    if ([self.delegate respondsToSelector:@selector(progressBar:didScrubToFraction:)]) {
        [self.delegate progressBar:self didScrubToFraction:_progress];
    }
    return YES;
}

- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    _progress = [self fractionForTouch:touch];
    self.scrubbing = NO;
    [self animateExpanded:NO];
    if ([self.delegate respondsToSelector:@selector(progressBar:didFinishScrubbingAtFraction:)]) {
        [self.delegate progressBar:self didFinishScrubbingAtFraction:_progress];
    }
}

- (void)cancelTrackingWithEvent:(UIEvent *)event {
    self.scrubbing = NO;
    [self animateExpanded:NO];
    if ([self.delegate respondsToSelector:@selector(progressBar:didFinishScrubbingAtFraction:)]) {
        [self.delegate progressBar:self didFinishScrubbingAtFraction:_progress];
    }
}

@end
