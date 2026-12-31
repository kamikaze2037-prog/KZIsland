#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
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
        // Confirmed on iPhone 7 iOS 15.8.8: _UIStatusBarVisualProvider_Split1125 is the real class!
        NSArray<NSString *> *candidates = @[
            @"_UIStatusBarVisualProvider_Split1125",
            @"_UIStatusBarVisualProvider_Split54",
            @"_UIStatusBarVisualProvider_Split58",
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

static NSArray<UIView *> *KZSBDisplayItemViewsForRegion(id region) {
    if (!region) return @[];
    NSMutableArray<UIView *> *out = [NSMutableArray array];
    id items = nil;
    NSArray<NSString *> *selectors = @[@"currentEnabledDisplayItems", @"enabledDisplayItems", @"displayItems"];
    for (NSString *selName in selectors) {
        SEL sel = NSSelectorFromString(selName);
        if ([region respondsToSelector:sel]) {
            @try {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
                items = [region performSelector:sel];
#pragma clang diagnostic pop
            } @catch (__unused NSException *e) {
                items = nil;
            }
            if ([items respondsToSelector:@selector(count)] && [(NSArray *)items count] > 0) {
                break;
            }
        }
    }
    if (items && [items conformsToProtocol:@protocol(NSFastEnumeration)]) {
        for (id item in (id<NSFastEnumeration>)items) {
            UIView *v = nil;
            @try {
                if ([item respondsToSelector:@selector(view)]) {
                    v = [item performSelector:@selector(view)];
                } else {
                    v = [item valueForKey:@"view"];
                }
            } @catch (__unused NSException *e) {}
            if ([v isKindOfClass:[UIView class]] && v.superview && !v.hidden && v.alpha > 0.05) {
                if (![out containsObject:v]) {
                    [out addObject:v];
                }
            }
        }
    }
    return out;
}

static void KZSBCollectForegroundFallback(UIView *container, UIView *coordView, CGFloat midX,
                                          NSMutableArray<UIView *> *leadOut,
                                          NSMutableArray<UIView *> *trailOut,
                                          int depth) {
    if (!container || depth > 4) return;
    for (UIView *sub in container.subviews) {
        if (sub.hidden || sub.alpha < 0.05) continue;
        // Skip pill/background shapes
        NSString *cls = NSStringFromClass([sub class]);
        if ([cls containsString:@"Pill"] && depth == 0) continue;

        CGRect f = [sub convertRect:sub.bounds toView:coordView];
        if (CGRectGetWidth(f) < 1.0 || CGRectGetHeight(f) < 1.0) continue;

        // If subview is a wide wrapper covering the whole bar, descend into it
        if (CGRectGetWidth(f) > 160.0 && sub.subviews.count > 0) {
            KZSBCollectForegroundFallback(sub, coordView, midX, leadOut, trailOut, depth + 1);
            continue;
        }
        // Treat compact icon/text view or sub-group as a single atomic unit
        if (CGRectGetMidX(f) < midX) {
            if (![leadOut containsObject:sub]) [leadOut addObject:sub];
        } else {
            if (![trailOut containsObject:sub]) [trailOut addObject:sub];
        }
    }
}

static NSArray<UIView *> *KZSBRemoveNestedViews(NSArray<UIView *> *views) {
    NSMutableArray<UIView *> *top = [NSMutableArray array];
    for (UIView *candidate in views) {
        BOOL nested = NO;
        for (UIView *other in views) {
            if (other != candidate && [candidate isDescendantOfView:other]) {
                nested = YES;
                break;
            }
        }
        if (!nested) [top addObject:candidate];
    }
    return top;
}

static CGRect KZSBMeasureAndReset(NSArray<UIView *> *views, UIView *coordView) {
    CGRect u = CGRectNull;
    for (UIView *v in views) {
        if (!CGAffineTransformIsIdentity(v.transform)) {
            v.transform = CGAffineTransformIdentity;
        }
        CGRect f = [v convertRect:v.bounds toView:coordView];
        if (CGRectGetWidth(f) < 1.0 || CGRectGetHeight(f) < 1.0) continue;
        u = CGRectIsNull(u) ? f : CGRectUnion(u, f);
    }
    return u;
}

static CGFloat KZSBApplyShift(NSArray<UIView *> *views, CGRect vis, CGFloat refW, BOOL isLeading, CGFloat edgeMargin) {
    if (views.count == 0 || CGRectIsNull(vis) || CGRectGetWidth(vis) < 2.0) return 0.0;
    CGFloat dx = 0.0;
    if (isLeading) {
        if (CGRectGetMinX(vis) < edgeMargin || (CGRectGetMinX(vis) > 58.0 && CGRectGetMaxX(vis) < refW * 0.42)) {
            dx = edgeMargin - CGRectGetMinX(vis);
        }
    } else {
        CGFloat targetMaxX = refW - edgeMargin;
        if (CGRectGetMaxX(vis) > targetMaxX || (CGRectGetMaxX(vis) < refW - 58.0 && CGRectGetMinX(vis) > refW * 0.58)) {
            dx = targetMaxX - CGRectGetMaxX(vis);
        }
    }
    if (fabs(dx) > 0.5 && fabs(dx) < 260.0) {
        CGAffineTransform tx = CGAffineTransformMakeTranslation(dx, 0.0);
        for (UIView *v in views) {
            v.transform = tx;
        }
        return dx;
    }
    return 0.0;
}

static NSString *KZSBFmtRect(CGRect r) {
    if (CGRectIsNull(r)) return @"null";
    return [NSString stringWithFormat:@"%.0f,%.0f,%.0f,%.0f",
            r.origin.x, r.origin.y, r.size.width, r.size.height];
}

static void KZSBWriteDiagIfSpringBoard(_UIStatusBar *sb, UIView *fg,
                                       NSInteger leadCount, NSInteger trailCount,
                                       BOOL usedFallback,
                                       CGRect leadVis, CGRect trailVis,
                                       CGFloat dxL, CGFloat dxR) {
    NSString *bundleID = [NSBundle mainBundle].bundleIdentifier ?: @"";
    if (![bundleID isEqualToString:@"com.apple.springboard"]) return;
    NSTimeInterval now = CACurrentMediaTime();
    if (now - gLastDiagWriteTime < 1.5) return;
    gLastDiagWriteTime = now;

    @try {
        id vp = [sb respondsToSelector:@selector(visualProvider)] ? [sb visualProvider] : nil;
        NSString *vpName = vp ? NSStringFromClass([vp class]) : @"nil";
        NSString *nsStr = @"?";
        if (vp) {
            Class vpCls = [vp class];
            SEL nsSel = @selector(notchSize);
            if ([vpCls respondsToSelector:nsSel]) {
                CGSize (*fn)(id, SEL) = (CGSize (*)(id, SEL))objc_msgSend;
                CGSize ns = fn(vpCls, nsSel);
                nsStr = [NSString stringWithFormat:@"%.0fx%.0f", ns.width, ns.height];
            }
        }
        NSString *info = [NSString stringWithFormat:
            @"vp=%@ ns=%@\nsb=%@ fgSubs=%lu fb=%d\nlCnt=%ld lvis=%@ dxL=%.1f\ntCnt=%ld tvis=%@ dxR=%.1f",
            vpName, nsStr,
            KZSBFmtRect(sb.frame), (unsigned long)fg.subviews.count, usedFallback ? 1 : 0,
            (long)leadCount, KZSBFmtRect(leadVis), dxL,
            (long)trailCount, KZSBFmtRect(trailVis), dxR];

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
        if (barW > screenW + 240.0) return;

        UIView *fg = [sb respondsToSelector:@selector(foregroundView)] ? [sb foregroundView] : sb;
        if (!fg) fg = sb;
        if (fg != sb && !CGAffineTransformIsIdentity(fg.transform)) {
            fg.transform = CGAffineTransformIdentity;
            if (barW <= screenW + 2.0) {
                fg.frame = sb.bounds;
            }
        }

        CGFloat refW = MIN(barW, screenW);
        CGFloat midX = refW * 0.5;
        NSDictionary *regions = [sb respondsToSelector:@selector(regions)] ? [sb regions] : nil;

        NSArray<UIView *> *leadRaw = [regions isKindOfClass:[NSDictionary class]]
                                     ? KZSBDisplayItemViewsForRegion(regions[@"leading"]) : @[];
        NSArray<UIView *> *trailRaw = [regions isKindOfClass:[NSDictionary class]]
                                      ? KZSBDisplayItemViewsForRegion(regions[@"trailing"]) : @[];

        BOOL usedFallback = NO;
        if (leadRaw.count == 0 && trailRaw.count == 0) {
            usedFallback = YES;
            NSMutableArray<UIView *> *lfb = [NSMutableArray array];
            NSMutableArray<UIView *> *tfb = [NSMutableArray array];
            KZSBCollectForegroundFallback(fg, sb, midX, lfb, tfb, 0);
            leadRaw = lfb;
            trailRaw = tfb;
        }

        NSArray<UIView *> *leadViews = KZSBRemoveNestedViews(leadRaw);
        NSArray<UIView *> *trailViews = KZSBRemoveNestedViews(trailRaw);

        // Reset transforms before measuring so repeated layout passes never accumulate drift
        CGRect leadVis = KZSBMeasureAndReset(leadViews, sb);
        CGRect trailVis = KZSBMeasureAndReset(trailViews, sb);

        CGFloat dxL = KZSBApplyShift(leadViews, leadVis, refW, YES, 18.0);
        CGFloat dxR = KZSBApplyShift(trailViews, trailVis, refW, NO, 18.0);

        // Ensure edge regions aren't clipped by parent bounds during transition
        KZSBWriteDiagIfSpringBoard(sb, fg, leadViews.count, trailViews.count, usedFallback, leadVis, trailVis, dxL, dxR);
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

#pragma mark - Proven Height Calibration (Split1125 confirmed on iOS 15.8.8)

%group CalibrateSplit1125
%hook _UIStatusBarVisualProvider_Split1125
+ (double)height { return 20.0; }
+ (CGSize)notchSize { CGSize o = %orig; return CGSizeMake(o.width, 18.0); }
+ (CGSize)pillSize { return CGSizeMake(48.0, 18.0); }
%end
%end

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

        if (NSClassFromString(@"_UIStatusBarVisualProvider_Split1125")) %init(CalibrateSplit1125);
        if (NSClassFromString(@"_UIStatusBarVisualProvider_Split54")) %init(CalibrateSplit54);
        if (NSClassFromString(@"_UIStatusBarVisualProvider_Split58")) %init(CalibrateSplit58);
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
