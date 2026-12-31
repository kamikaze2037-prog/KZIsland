#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>

static NSString *const kKZPrefsDomain = @"com.kz.kzisland";

static BOOL gStatusBarXEnabled = YES;
static BOOL gStatusBarBatteryPercent = YES;
static BOOL gStatusBarHideBreadcrumb = YES;

static BOOL KZSBReadBool(CFStringRef key, BOOL fallback) {
    CFPropertyListRef val = CFPreferencesCopyAppValue(key, (__bridge CFStringRef)kKZPrefsDomain);
    if (!val) return fallback;
    BOOL out = fallback;
    if (CFGetTypeID(val) == CFBooleanGetTypeID()) {
        out = CFBooleanGetValue((CFBooleanRef)val);
    } else if (CFGetTypeID(val) == CFNumberGetTypeID()) {
        int n = 0;
        if (CFNumberGetValue((CFNumberRef)val, kCFNumberIntType, &n)) {
            out = (n != 0);
        }
    }
    CFRelease(val);
    return out;
}

static void KZSBLoadPrefs(void) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kKZPrefsDomain);
    gStatusBarXEnabled = KZSBReadBool(CFSTR("statusBarXEnabled"), YES);
    gStatusBarBatteryPercent = KZSBReadBool(CFSTR("statusBarBatteryPercent"), YES);
    gStatusBarHideBreadcrumb = KZSBReadBool(CFSTR("statusBarHideBreadcrumb"), YES);
}

static Class KZSBTargetSplitClass(void) {
    static Class cached = Nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSArray<NSString *> *candidates = @[
            @"_UIStatusBarVisualProvider_Split58",
            @"_UIStatusBarVisualProvider_Split54",
            @"_UIStatusBarVisualProvider_Split1125",
            @"_UIStatusBarVisualProvider_Split61",
            @"_UIStatusBarVisualProvider_Split1170",
            @"_UIStatusBarVisualProvider_Split108"
        ];
        for (NSString *name in candidates) {
            Class cls = NSClassFromString(name);
            if (cls) {
                cached = cls;
                break;
            }
        }
    });
    return cached;
}

static BOOL KZSBIsPhoneScreen(UIScreen *screen) {
    if (!screen) return YES;
    if ([screen respondsToSelector:@selector(traitCollection)]) {
        UIUserInterfaceIdiom idiom = screen.traitCollection.userInterfaceIdiom;
        if (idiom != UIUserInterfaceIdiomUnspecified && idiom != UIUserInterfaceIdiomPhone) {
            return NO;
        }
    }
    return YES;
}

static BOOL KZSBShouldReplaceProviderClass(Class cls) {
    if (!cls) return YES;
    const char *name = class_getName(cls);
    if (!name) return YES;
    NSString *s = [NSString stringWithUTF8String:name];
    if ([s containsString:@"CarPlay"] || [s containsString:@"Pad"]) return NO;
    if ([s containsString:@"Split"]) return NO;
    return YES;
}

@interface _UIStatusBar : UIView
+ (double)_effectiveScaleForVisualProviderClass:(Class)cls targetScreen:(UIScreen *)screen;
- (CGAffineTransform)_effectiveScaleTransform;
- (Class)_visualProviderClass;
- (void)_setVisualProviderClass:(Class)cls;
- (UIScreen *)_effectiveTargetScreen;
- (UIView *)foregroundView;
- (NSDictionary *)regions;
@end

@interface SBIconListGridLayoutConfiguration : NSObject
- (NSUInteger)numberOfPortraitRows;
@end

@interface CCUIHeaderPocketView : UIView
- (UIView *)statusBar;
- (UIView *)sensorStatusView;
@end

static CGFloat KZSBScreenWidth(void) {
    CGRect b = [UIScreen mainScreen].bounds;
    CGFloat w = MIN(CGRectGetWidth(b), CGRectGetHeight(b));
    return (w >= 300.0 && w <= 500.0) ? w : 375.0;
}

static CGFloat KZSBScreenNativeScale(void) {
    CGFloat s = [UIScreen mainScreen].nativeScale;
    return (s >= 1.0 && s <= 4.0) ? s : 2.0;
}

static CGFloat KZSBScreenNativeWidth(void) {
    CGRect nb = [UIScreen mainScreen].nativeBounds;
    CGFloat w = MIN(CGRectGetWidth(nb), CGRectGetHeight(nb));
    return (w >= 600.0 && w <= 1600.0) ? w : (KZSBScreenWidth() * KZSBScreenNativeScale());
}

static CGRect KZSBVisibleBoundsInView(UIView *container, UIView *targetView) {
    CGRect result = CGRectNull;
    if (!container || !targetView) return result;
    for (UIView *sub in container.subviews) {
        if (sub.hidden || sub.alpha < 0.05) continue;
        CGRect f = [container convertRect:sub.frame toView:targetView];
        if (CGRectGetWidth(f) < 1.0 || CGRectGetHeight(f) < 1.0) continue;
        // Recurse one level if wrapper view holds actual glyphs/icons
        CGRect childUnion = CGRectNull;
        if (sub.subviews.count > 0 && CGRectGetWidth(f) > 120.0) {
            childUnion = KZSBVisibleBoundsInView(sub, targetView);
        }
        CGRect useRect = CGRectIsNull(childUnion) ? f : childUnion;
        result = CGRectIsNull(result) ? useRect : CGRectUnion(result, useRect);
    }
    return result;
}

static void KZSBClampRegion(id region, UIView *statusBar, UIView *coordView, CGFloat refW, BOOL isLeading, CGFloat edgeMargin) {
    if (!region || !statusBar || !coordView || refW < 280.0) return;
    @try {
        UIView *cv = nil;
        @try { cv = [region valueForKey:@"contentView"]; } @catch (__unused NSException *e) {}
        if (!cv || ![cv isKindOfClass:[UIView class]]) {
            @try { cv = [region valueForKey:@"containerView"]; } @catch (__unused NSException *e) {}
        }
        if (!cv || ![cv isKindOfClass:[UIView class]] || cv.hidden || cv.alpha < 0.05) return;

        // Reset before measuring so repeated layout passes never accumulate drift
        cv.transform = CGAffineTransformIdentity;

        CGRect vis = KZSBVisibleBoundsInView(cv, coordView);
        if (CGRectIsNull(vis) || CGRectGetWidth(vis) < 2.0) return;

        CGFloat dx = 0.0;
        if (isLeading) {
            if (CGRectGetMinX(vis) < edgeMargin) {
                dx = edgeMargin - CGRectGetMinX(vis);
            } else if (CGRectGetMinX(vis) > 64.0 && CGRectGetMaxX(vis) < refW * 0.42) {
                dx = edgeMargin - CGRectGetMinX(vis);
            }
        } else {
            CGFloat targetMaxX = refW - edgeMargin;
            if (CGRectGetMaxX(vis) > targetMaxX) {
                dx = targetMaxX - CGRectGetMaxX(vis);
            } else if (CGRectGetMaxX(vis) < refW - 64.0 && CGRectGetMinX(vis) > refW * 0.58) {
                dx = targetMaxX - CGRectGetMaxX(vis);
            }
        }

        if (fabs(dx) > 0.5 && fabs(dx) < 240.0) {
            cv.transform = CGAffineTransformMakeTranslation(dx, 0.0);
        }
    } @catch (__unused NSException *e) {}
}

#pragma mark - iPhone X Split Status Bar Selection (iOS 15.8.8 Real Entry Points!)

%group StatusBarXCore

%hook _UIStatusBar

// Guard against any 3x/2x scale transform on iPhone 7 (nativeScale 2.0)
+ (double)_effectiveScaleForVisualProviderClass:(Class)cls targetScreen:(UIScreen *)screen {
    if (KZSBIsPhoneScreen(screen)) {
        return 1.0;
    }
    return %orig;
}

- (CGAffineTransform)_effectiveScaleTransform {
    UIScreen *screen = [self respondsToSelector:@selector(_effectiveTargetScreen)] ? [self _effectiveTargetScreen] : nil;
    if (KZSBIsPhoneScreen(screen)) {
        return CGAffineTransformIdentity;
    }
    return %orig;
}

- (Class)_visualProviderClass {
    UIScreen *screen = [self respondsToSelector:@selector(_effectiveTargetScreen)] ? [self _effectiveTargetScreen] : nil;
    Class orig = %orig;
    if (KZSBIsPhoneScreen(screen) && KZSBShouldReplaceProviderClass(orig)) {
        Class target = KZSBTargetSplitClass();
        if (target) return target;
    }
    return orig;
}

- (void)_setVisualProviderClass:(Class)cls {
    UIScreen *screen = [self respondsToSelector:@selector(_effectiveTargetScreen)] ? [self _effectiveTargetScreen] : nil;
    if (KZSBIsPhoneScreen(screen) && KZSBShouldReplaceProviderClass(cls)) {
        Class target = KZSBTargetSplitClass();
        if (target) {
            %orig(target);
            return;
        }
    }
    %orig(cls);
}

- (void)_prepareVisualProviderIfNeeded {
    UIScreen *screen = [self respondsToSelector:@selector(_effectiveTargetScreen)] ? [self _effectiveTargetScreen] : nil;
    if (KZSBIsPhoneScreen(screen)) {
        Class target = KZSBTargetSplitClass();
        Class current = [self respondsToSelector:@selector(_visualProviderClass)] ? [self _visualProviderClass] : Nil;
        if (target && KZSBShouldReplaceProviderClass(current) && [self respondsToSelector:@selector(_setVisualProviderClass:)]) {
            [self _setVisualProviderClass:target];
        }
    }
    %orig;
}

- (void)layoutSubviews {
    %orig;
    @try {
        UIScreen *screen = [self respondsToSelector:@selector(_effectiveTargetScreen)] ? [self _effectiveTargetScreen] : nil;
        if (!KZSBIsPhoneScreen(screen)) return;

        CGFloat barW = CGRectGetWidth(self.bounds);
        CGFloat barH = CGRectGetHeight(self.bounds);
        if (barW < 280.0 || barH < 10.0) return;

        // Skip Control Center's expanded status bar (handled by CCGapFix)
        Class ccCls = NSClassFromString(@"CCUIStatusBar");
        if (ccCls && ([self.superview isKindOfClass:ccCls] || [self.superview.superview isKindOfClass:ccCls])) {
            return;
        }

        CGFloat screenW = KZSBScreenWidth();
        UIView *coordView = self;
        CGFloat refW = barW;
        if (self.window && CGRectGetWidth(self.window.bounds) >= 300.0 && CGRectGetWidth(self.window.bounds) <= 500.0) {
            if (barW > CGRectGetWidth(self.window.bounds) + 1.0) {
                coordView = self.window;
                refW = CGRectGetWidth(self.window.bounds);
            }
        } else if (barW > screenW + 1.0) {
            refW = screenW;
        }

        // Remove any residual 1.5x scale transform on foregroundView
        UIView *fg = [self respondsToSelector:@selector(foregroundView)] ? [self foregroundView] : nil;
        if (fg && !CGAffineTransformIsIdentity(fg.transform)) {
            fg.transform = CGAffineTransformIdentity;
            if (barW <= screenW + 2.0) {
                fg.frame = self.bounds;
            }
        }

        // Guarantee both ears sit cleanly inside [14pt, refW - 14pt] on iPhone 7
        NSDictionary *regions = [self respondsToSelector:@selector(regions)] ? [self regions] : nil;
        if ([regions isKindOfClass:[NSDictionary class]]) {
            KZSBClampRegion(regions[@"leading"], self, coordView, refW, YES, 14.0);
            KZSBClampRegion(regions[@"trailing"], self, coordView, refW, NO, 14.0);
        }
    } @catch (__unused NSException *e) {}
}

%end

%end

%group HookVPiOS

%hook _UIStatusBarVisualProvider_iOS

+ (Class)visualProviderSubclassForScreen:(UIScreen *)screen visualProviderInfo:(id)info {
    if (KZSBIsPhoneScreen(screen)) {
        Class target = KZSBTargetSplitClass();
        if (target) return target;
    }
    return %orig;
}

+ (Class)class {
    Class target = KZSBTargetSplitClass();
    return target ?: %orig;
}

%end

%end

%group HookVPPhone

%hook _UIStatusBarVisualProvider_Phone

+ (Class)visualProviderSubclassForScreen:(UIScreen *)screen visualProviderInfo:(id)info {
    if (KZSBIsPhoneScreen(screen)) {
        Class target = KZSBTargetSplitClass();
        if (target) return target;
    }
    return %orig;
}

%end

%end

%group HookVPSplit

%hook _UIStatusBarVisualProvider_Split

+ (BOOL)scalesWithScreenNativeScale {
    return NO;
}

+ (double)referenceScale {
    return KZSBScreenNativeScale();
}

+ (double)referenceWidth {
    return KZSBScreenWidth();
}

+ (double)nativeDisplayWidth {
    return KZSBScreenNativeWidth();
}

+ (double)referenceScreenScale {
    return KZSBScreenNativeScale();
}

+ (Class)visualProviderSubclassForScreen:(UIScreen *)screen visualProviderInfo:(id)info {
    if (KZSBIsPhoneScreen(screen)) {
        Class target = KZSBTargetSplitClass();
        if (target) return target;
    }
    return %orig;
}

%end

%end

#pragma mark - Compact Calibration for iPhone 7 (375pt width, 2x nativeScale, 22pt status bar)

static CGSize KZSBCalibrateNotchSize(CGSize orig) {
    // 154pt center gap leaves ~110.5pt per ear on 375pt iPhone 7 (plenty for clock + signal/Wi-Fi/battery%)
    CGFloat w = (orig.width > 160.0 || orig.width < 100.0) ? 154.0 : orig.width;
    return CGSizeMake(w, 20.0);
}

%group CalibrateSplit58
%hook _UIStatusBarVisualProvider_Split58
+ (BOOL)scalesWithScreenNativeScale { return NO; }
+ (double)referenceScale { return KZSBScreenNativeScale(); }
+ (double)referenceWidth { return KZSBScreenWidth(); }
+ (double)nativeDisplayWidth { return KZSBScreenNativeWidth(); }
+ (double)height { return 22.0; }
+ (CGSize)notchSize { return KZSBCalibrateNotchSize(%orig); }
+ (CGSize)pillSize { return CGSizeMake(48.0, 18.0); }
%end
%end

%group CalibrateSplit54
%hook _UIStatusBarVisualProvider_Split54
+ (BOOL)scalesWithScreenNativeScale { return NO; }
+ (double)referenceScale { return KZSBScreenNativeScale(); }
+ (double)referenceWidth { return KZSBScreenWidth(); }
+ (double)nativeDisplayWidth { return KZSBScreenNativeWidth(); }
+ (double)height { return 22.0; }
+ (CGSize)notchSize { return KZSBCalibrateNotchSize(%orig); }
+ (CGSize)pillSize { return CGSizeMake(48.0, 18.0); }
%end
%end

%group CalibrateSplit1125
%hook _UIStatusBarVisualProvider_Split1125
+ (BOOL)scalesWithScreenNativeScale { return NO; }
+ (double)referenceScale { return KZSBScreenNativeScale(); }
+ (double)referenceWidth { return KZSBScreenWidth(); }
+ (double)nativeDisplayWidth { return KZSBScreenNativeWidth(); }
+ (double)height { return 22.0; }
+ (CGSize)notchSize { return KZSBCalibrateNotchSize(%orig); }
+ (CGSize)pillSize { return CGSizeMake(48.0, 18.0); }
%end
%end

%group CalibrateSplit61
%hook _UIStatusBarVisualProvider_Split61
+ (BOOL)scalesWithScreenNativeScale { return NO; }
+ (double)referenceScale { return KZSBScreenNativeScale(); }
+ (double)referenceWidth { return KZSBScreenWidth(); }
+ (double)nativeDisplayWidth { return KZSBScreenNativeWidth(); }
+ (double)height { return 22.0; }
+ (CGSize)notchSize { return KZSBCalibrateNotchSize(%orig); }
+ (CGSize)pillSize { return CGSizeMake(48.0, 18.0); }
%end
%end

%group CalibrateSplit1170
%hook _UIStatusBarVisualProvider_Split1170
+ (BOOL)scalesWithScreenNativeScale { return NO; }
+ (double)referenceScale { return KZSBScreenNativeScale(); }
+ (double)referenceWidth { return KZSBScreenWidth(); }
+ (double)nativeDisplayWidth { return KZSBScreenNativeWidth(); }
+ (double)height { return 22.0; }
+ (CGSize)notchSize { return KZSBCalibrateNotchSize(%orig); }
+ (CGSize)pillSize { return CGSizeMake(48.0, 18.0); }
%end
%end

%group CalibrateSplit108
%hook _UIStatusBarVisualProvider_Split108
+ (BOOL)scalesWithScreenNativeScale { return NO; }
+ (double)referenceScale { return KZSBScreenNativeScale(); }
+ (double)referenceWidth { return KZSBScreenWidth(); }
+ (double)nativeDisplayWidth { return KZSBScreenNativeWidth(); }
+ (double)height { return 22.0; }
+ (CGSize)notchSize { return KZSBCalibrateNotchSize(%orig); }
+ (CGSize)pillSize { return CGSizeMake(48.0, 18.0); }
%end
%end

#pragma mark - Battery Percentage Inside Icon

%group BatteryPercent

%hook _UIBatteryView

- (BOOL)_currentlyShowsPercentage {
    return YES;
}

- (BOOL)_shouldShowBolt {
    return NO;
}

%end

%hook _UIStatusBarStringView

- (void)setText:(NSString *)text {
    if ([text isKindOfClass:[NSString class]] && text.length <= 6 && [text containsString:@"%"]) {
        return;
    }
    %orig;
}

%end

%end

#pragma mark - Hide Breadcrumb (< Back to App)

%group HideBreadcrumb

%hook _UIStatusBarData

- (void)setBackNavigationEntry:(id)entry {
    return;
}

%end

%end

#pragma mark - SpringBoard Home Screen & Control Center Calibration

%group SBIconSpacing

%hook SBIconListGridLayoutConfiguration

- (UIEdgeInsets)portraitLayoutInsets {
    UIEdgeInsets insets = %orig;
    NSUInteger rows = 0;
    if ([self respondsToSelector:@selector(numberOfPortraitRows)]) {
        rows = [self numberOfPortraitRows];
    }
    if (rows > 0 && rows <= 3) return insets;
    return UIEdgeInsetsMake(insets.top + 8.0, insets.left, insets.bottom, insets.right);
}

%end

%end

%group CCStatusBarFix

%hook CCUIStatusBar

- (NSUInteger)leadingState {
    return 1;
}

- (NSUInteger)trailingState {
    return 1;
}

%end

%end

%group CCGapFix

%hook CCUIHeaderPocketView

- (void)setFrame:(CGRect)frame {
    if (CGRectGetHeight(frame) > 60.0 && frame.origin.y > -12.0) {
        frame.origin.y = -12.0;
    }
    %orig(frame);
}

- (void)setEdgeInsets:(UIEdgeInsets)insets {
    if (insets.top > 24.0) {
        insets.top = 20.0;
    }
    %orig(insets);
}

- (double)additionalHeightForOrientation:(long long)orientation {
    double h = %orig;
    if (orientation == 1 && h > 24.0) {
        return h - 24.0;
    }
    return h;
}

- (void)layoutSubviews {
    %orig;
    @try {
        UIView *sb = [self respondsToSelector:@selector(statusBar)] ? [self statusBar] : nil;
        if (!sb) return;
        UIView *sv = [self respondsToSelector:@selector(sensorStatusView)] ? [self sensorStatusView] : nil;
        BOOL hasSensor = (sv && !sv.hidden && sv.alpha > 0.05 && CGRectGetHeight(sv.frame) > 4.0);
        CGFloat minAllowedY = hasSensor ? MAX(32.0, CGRectGetMaxY(sv.frame) + 4.0) : 24.0;
        CGRect sbFrame = sb.frame;
        if (sbFrame.origin.y > minAllowedY + 2.0) {
            sbFrame.origin.y = minAllowedY;
            sb.frame = sbFrame;
        }
    } @catch (__unused NSException *e) {}
}

%end

%end

#pragma mark - Constructor

%ctor {
    @autoreleasepool {
        NSString *bundleID = [NSBundle mainBundle].bundleIdentifier ?: @"";
        BOOL isSpringBoard = [bundleID isEqualToString:@"com.apple.springboard"];
        NSString *execPath = [NSBundle mainBundle].executablePath ?: @"";
        BOOL isApp = ([execPath containsString:@"/Applications/"] ||
                      [execPath containsString:@"/Bundle/Application/"]);

        if (!isSpringBoard && !isApp) {
            return;
        }

        KZSBLoadPrefs();
        if (!gStatusBarXEnabled) {
            return;
        }

        dlopen("/System/Library/PrivateFrameworks/UIKitCore.framework/UIKitCore", RTLD_LAZY);

        if (!KZSBTargetSplitClass()) {
            return;
        }

        if (NSClassFromString(@"_UIStatusBar")) {
            %init(StatusBarXCore);
        }
        if (NSClassFromString(@"_UIStatusBarVisualProvider_iOS")) {
            %init(HookVPiOS);
        }
        if (NSClassFromString(@"_UIStatusBarVisualProvider_Phone")) {
            %init(HookVPPhone);
        }
        if (NSClassFromString(@"_UIStatusBarVisualProvider_Split")) {
            %init(HookVPSplit);
        }

        if (NSClassFromString(@"_UIStatusBarVisualProvider_Split58")) %init(CalibrateSplit58);
        if (NSClassFromString(@"_UIStatusBarVisualProvider_Split54")) %init(CalibrateSplit54);
        if (NSClassFromString(@"_UIStatusBarVisualProvider_Split1125")) %init(CalibrateSplit1125);
        if (NSClassFromString(@"_UIStatusBarVisualProvider_Split61")) %init(CalibrateSplit61);
        if (NSClassFromString(@"_UIStatusBarVisualProvider_Split1170")) %init(CalibrateSplit1170);
        if (NSClassFromString(@"_UIStatusBarVisualProvider_Split108")) %init(CalibrateSplit108);

        if (gStatusBarBatteryPercent && NSClassFromString(@"_UIBatteryView") && NSClassFromString(@"_UIStatusBarStringView")) {
            %init(BatteryPercent);
        }
        if (gStatusBarHideBreadcrumb && NSClassFromString(@"_UIStatusBarData")) {
            %init(HideBreadcrumb);
        }
        if (isSpringBoard) {
            if (NSClassFromString(@"SBIconListGridLayoutConfiguration")) {
                %init(SBIconSpacing);
            }
            if (NSClassFromString(@"CCUIStatusBar")) {
                %init(CCStatusBarFix);
            }
            if (NSClassFromString(@"CCUIHeaderPocketView")) {
                %init(CCGapFix);
            }
        }
    }
}
