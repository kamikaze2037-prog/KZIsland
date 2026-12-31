#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>

static NSString *const kKZPrefsDomain = @"com.kz.kzisland";
static NSString *const kKZDiagKey = @"debugStatusBarInfo";

static BOOL gStatusBarXEnabled = YES;
static BOOL gStatusBarBatteryPercent = YES;
static BOOL gStatusBarHideBreadcrumb = YES;
static NSTimeInterval gLastDiagWriteTime = 0.0;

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
        // Prefer Split54 (Little12's exact 375pt iPhone 12 mini provider), then Split58 (HalFiPad).
        NSArray<NSString *> *candidates = @[
            @"_UIStatusBarVisualProvider_Split54",
            @"_UIStatusBarVisualProvider_Split58",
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
- (Class)_visualProviderClass;
- (void)_setVisualProviderClass:(Class)cls;
- (UIScreen *)_effectiveTargetScreen;
- (UIView *)foregroundView;
- (NSDictionary *)regions;
- (id)visualProvider;
@end

@interface UIStatusBar_Modern : UIView
- (_UIStatusBar *)statusBar;
@end

@interface SBIconListGridLayoutConfiguration : NSObject
- (NSUInteger)numberOfPortraitRows;
@end

static CGFloat KZSBScreenWidth(void) {
    CGRect b = [UIScreen mainScreen].bounds;
    CGFloat w = MIN(CGRectGetWidth(b), CGRectGetHeight(b));
    return (w >= 300.0 && w <= 500.0) ? w : 375.0;
}

static BOOL KZSBIsLeafContentView(UIView *v) {
    if (!v) return NO;
    if ([v isKindOfClass:[UILabel class]] || [v isKindOfClass:[UIImageView class]]) return YES;
    NSString *cls = NSStringFromClass([v class]);
    if ([cls containsString:@"StringView"] ||
        [cls containsString:@"BatteryView"] ||
        [cls containsString:@"SignalView"] ||
        [cls containsString:@"Wifi"] ||
        [cls containsString:@"ImageView"] ||
        [cls containsString:@"Glyph"] ||
        [cls containsString:@"Icon"]) {
        return YES;
    }
    return (v.subviews.count == 0);
}

static CGRect KZSBLeafVisibleBoundsInView(UIView *root, UIView *targetView, int depth) {
    if (!root || !targetView || depth > 8) return CGRectNull;
    CGRect result = CGRectNull;
    for (UIView *sub in root.subviews) {
        if (sub.hidden || sub.alpha < 0.05) continue;
        CGRect f = [root convertRect:sub.bounds toView:targetView];
        if (CGRectGetWidth(f) < 1.0 || CGRectGetHeight(f) < 1.0) continue;

        CGRect subRect = CGRectNull;
        if (KZSBIsLeafContentView(sub) || sub.subviews.count == 0) {
            // Skip suspicious full-width empty container views
            if (CGRectGetWidth(f) < 180.0) {
                subRect = f;
            }
        } else {
            subRect = KZSBLeafVisibleBoundsInView(sub, targetView, depth + 1);
            if (CGRectIsNull(subRect) && CGRectGetWidth(f) < 140.0) {
                subRect = f;
            }
        }
        if (!CGRectIsNull(subRect)) {
            result = CGRectIsNull(result) ? subRect : CGRectUnion(result, subRect);
        }
    }
    return result;
}

static UIView *KZSBRegionView(id region) {
    if (!region) return nil;
    UIView *cv = nil;
    @try { cv = [region valueForKey:@"contentView"]; } @catch (__unused NSException *e) {}
    if ([cv isKindOfClass:[UIView class]]) return cv;
    @try { cv = [region valueForKey:@"containerView"]; } @catch (__unused NSException *e) {}
    if ([cv isKindOfClass:[UIView class]]) return cv;
    return nil;
}

static CGRect KZSBClampRegion(id region, UIView *coordView, CGFloat refW, BOOL isLeading, CGFloat edgeMargin) {
    UIView *cv = KZSBRegionView(region);
    if (!cv || !coordView || refW < 280.0 || cv.hidden || cv.alpha < 0.05) return CGRectNull;

    cv.transform = CGAffineTransformIdentity;
    CGRect vis = KZSBLeafVisibleBoundsInView(cv, coordView, 0);
    if (CGRectIsNull(vis) || CGRectGetWidth(vis) < 2.0) return vis;

    CGFloat dx = 0.0;
    if (isLeading) {
        if (CGRectGetMinX(vis) < edgeMargin || (CGRectGetMinX(vis) > 64.0 && CGRectGetMaxX(vis) < refW * 0.42)) {
            dx = edgeMargin - CGRectGetMinX(vis);
        }
    } else {
        CGFloat targetMaxX = refW - edgeMargin;
        if (CGRectGetMaxX(vis) > targetMaxX || (CGRectGetMaxX(vis) < refW - 64.0 && CGRectGetMinX(vis) > refW * 0.58)) {
            dx = targetMaxX - CGRectGetMaxX(vis);
        }
    }

    if (fabs(dx) > 0.5 && fabs(dx) < 260.0) {
        cv.transform = CGAffineTransformMakeTranslation(dx, 0.0);
    }
    return vis;
}

static NSString *KZSBFmtRect(CGRect r) {
    if (CGRectIsNull(r)) return @"null";
    return [NSString stringWithFormat:@"%.0f,%.0f,%.0f,%.0f",
            r.origin.x, r.origin.y, r.size.width, r.size.height];
}

static void KZSBWriteDiagIfSpringBoard(_UIStatusBar *sb, UIView *coordView, CGRect leadVis, CGRect trailVis, NSDictionary *regions) {
    NSString *bundleID = [NSBundle mainBundle].bundleIdentifier ?: @"";
    if (![bundleID isEqualToString:@"com.apple.springboard"]) return;
    NSTimeInterval now = CACurrentMediaTime();
    if (now - gLastDiagWriteTime < 2.0) return;
    gLastDiagWriteTime = now;

    @try {
        id vp = [sb respondsToSelector:@selector(visualProvider)] ? [sb visualProvider] : nil;
        UIView *fg = [sb respondsToSelector:@selector(foregroundView)] ? [sb foregroundView] : nil;
        NSString *vpName = vp ? NSStringFromClass([vp class]) : @"nil";
        NSString *keys = [regions isKindOfClass:[NSDictionary class]] ? [[regions allKeys] componentsJoinedByString:@","] : @"nil";
        CGAffineTransform st = sb.transform;
        CGAffineTransform ft = fg ? fg.transform : CGAffineTransformIdentity;
        CGRect supF = sb.superview ? sb.superview.frame : CGRectNull;
        CGAffineTransform supt = sb.superview ? sb.superview.transform : CGAffineTransformIdentity;
        CGRect winB = sb.window ? sb.window.bounds : CGRectNull;
        UIView *lcv = KZSBRegionView(regions[@"leading"]);
        UIView *tcv = KZSBRegionView(regions[@"trailing"]);
        CGRect lcf = (lcv && coordView) ? [lcv convertRect:lcv.bounds toView:coordView] : CGRectNull;
        CGRect tcf = (tcv && coordView) ? [tcv convertRect:tcv.bounds toView:coordView] : CGRectNull;

        NSString *info = [NSString stringWithFormat:
            @"vp=%@\nwin=%@\nsup=%@ t=(%.2f,%.2f)\nsb=%@ t=(%.2f,%.2f)\nfg=%@ t=(%.2f,%.2f)\nkeys=%@\nlcv=%@ lvis=%@\ntcv=%@ tvis=%@\ncoord=%@ screen=%.0fx%.0f@%.0f",
            vpName, KZSBFmtRect(winB),
            KZSBFmtRect(supF), supt.a, supt.d,
            KZSBFmtRect(sb.frame), st.a, st.d,
            fg ? KZSBFmtRect(fg.frame) : @"nil", ft.a, ft.d,
            keys,
            KZSBFmtRect(lcf), KZSBFmtRect(leadVis),
            KZSBFmtRect(tcf), KZSBFmtRect(trailVis),
            coordView ? NSStringFromClass([coordView class]) : @"nil",
            [UIScreen mainScreen].bounds.size.width,
            [UIScreen mainScreen].bounds.size.height,
            [UIScreen mainScreen].nativeScale];

        CFPreferencesSetAppValue((__bridge CFStringRef)kKZDiagKey,
                                 (__bridge CFPropertyListRef)info,
                                 (__bridge CFStringRef)kKZPrefsDomain);
        CFPreferencesAppSynchronize((__bridge CFStringRef)kKZPrefsDomain);
    } @catch (__unused NSException *e) {}
}

static void KZSBApplyLayoutFix(_UIStatusBar *sb) {
    if (!sb) return;
    @try {
        UIScreen *screen = [sb respondsToSelector:@selector(_effectiveTargetScreen)] ? [sb _effectiveTargetScreen] : nil;
        if (!KZSBIsPhoneScreen(screen)) return;

        CGFloat barW = CGRectGetWidth(sb.bounds);
        CGFloat barH = CGRectGetHeight(sb.bounds);
        if (barW < 280.0 || barH < 10.0) return;

        // Leave Control Center's expanded status bar completely untouched
        Class ccCls = NSClassFromString(@"CCUIStatusBar");
        if (ccCls && ([sb.superview isKindOfClass:ccCls] || [sb.superview.superview isKindOfClass:ccCls])) {
            return;
        }

        CGFloat screenW = KZSBScreenWidth();
        // Skip wide landscape bars
        if (barW > screenW + 240.0) return;

        UIView *fg = [sb respondsToSelector:@selector(foregroundView)] ? [sb foregroundView] : nil;
        if (fg && !CGAffineTransformIsIdentity(fg.transform)) {
            fg.transform = CGAffineTransformIdentity;
            if (barW <= screenW + 2.0) {
                fg.frame = sb.bounds;
            }
        }

        UIView *coordView = sb;
        CGFloat refW = MIN(barW, screenW);
        if (sb.window) {
            CGFloat winW = CGRectGetWidth(sb.window.bounds);
            if (winW >= 300.0 && winW <= 500.0 && (barW > winW + 1.0 || fabs(CGRectGetMinX(sb.frame)) > 1.0)) {
                coordView = sb.window;
                refW = winW;
            }
        }

        NSDictionary *regions = [sb respondsToSelector:@selector(regions)] ? [sb regions] : nil;
        CGRect leadVis = CGRectNull;
        CGRect trailVis = CGRectNull;
        if ([regions isKindOfClass:[NSDictionary class]]) {
            leadVis = KZSBClampRegion(regions[@"leading"], coordView, refW, YES, 16.0);
            trailVis = KZSBClampRegion(regions[@"trailing"], coordView, refW, NO, 16.0);
        }

        KZSBWriteDiagIfSpringBoard(sb, coordView, leadVis, trailVis, regions);
    } @catch (__unused NSException *e) {}
}

#pragma mark - iPhone X Split Status Bar Selection (iOS 15.8.8 Real Entry Points)

%group StatusBarXCore

%hook _UIStatusBar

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
    KZSBApplyLayoutFix(self);
    // Run one more pass on the next runloop turn after Auto Layout settles subview frames
    __weak _UIStatusBar *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong _UIStatusBar *s = weakSelf;
        if (s) KZSBApplyLayoutFix(s);
    });
}

%end

%end

%group ModernSBHook

%hook UIStatusBar_Modern

- (void)layoutSubviews {
    %orig;
    _UIStatusBar *sb = [self respondsToSelector:@selector(statusBar)] ? [self statusBar] : nil;
    if (sb) {
        KZSBApplyLayoutFix(sb);
    }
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

+ (Class)visualProviderSubclassForScreen:(UIScreen *)screen visualProviderInfo:(id)info {
    if (KZSBIsPhoneScreen(screen)) {
        Class target = KZSBTargetSplitClass();
        if (target) return target;
    }
    return %orig;
}

%end

%end

#pragma mark - Proven Little12 / HalFiPad Height Calibration (do NOT alter referenceScale/nativeDisplayWidth)

%group CalibrateSplit54
%hook _UIStatusBarVisualProvider_Split54
+ (double)height { return 20.0; }
+ (CGSize)notchSize { CGSize o = %orig; return CGSizeMake(o.width, 18.0); }
+ (CGSize)pillSize { return CGSizeMake(48.0, 18.0); }
%end
%end

%group CalibrateSplit58
%hook _UIStatusBarVisualProvider_Split58
+ (double)height { return 20.0; }
+ (CGSize)notchSize { CGSize o = %orig; return CGSizeMake(o.width, 18.0); }
+ (CGSize)pillSize { return CGSizeMake(48.0, 18.0); }
%end
%end

%group CalibrateSplit1125
%hook _UIStatusBarVisualProvider_Split1125
+ (double)height { return 20.0; }
+ (CGSize)notchSize { CGSize o = %orig; return CGSizeMake(o.width, 18.0); }
+ (CGSize)pillSize { return CGSizeMake(48.0, 18.0); }
%end
%end

%group CalibrateSplit61
%hook _UIStatusBarVisualProvider_Split61
+ (double)height { return 20.0; }
+ (CGSize)notchSize { CGSize o = %orig; return CGSizeMake(o.width, 18.0); }
+ (CGSize)pillSize { return CGSizeMake(48.0, 18.0); }
%end
%end

%group CalibrateSplit1170
%hook _UIStatusBarVisualProvider_Split1170
+ (double)height { return 20.0; }
+ (CGSize)notchSize { CGSize o = %orig; return CGSizeMake(o.width, 18.0); }
+ (CGSize)pillSize { return CGSizeMake(48.0, 18.0); }
%end
%end

%group CalibrateSplit108
%hook _UIStatusBarVisualProvider_Split108
+ (double)height { return 20.0; }
+ (CGSize)notchSize { CGSize o = %orig; return CGSizeMake(o.width, 18.0); }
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

#pragma mark - SpringBoard Home Screen & Control Center Status Bar Fix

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
        if (NSClassFromString(@"UIStatusBar_Modern")) {
            %init(ModernSBHook);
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

        if (NSClassFromString(@"_UIStatusBarVisualProvider_Split54")) %init(CalibrateSplit54);
        if (NSClassFromString(@"_UIStatusBarVisualProvider_Split58")) %init(CalibrateSplit58);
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
        }
    }
}
