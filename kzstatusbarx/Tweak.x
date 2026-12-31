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
        // Little16 (proven on iPhone 8 375x667@2x, iOS 15–16):
        // Prefer Split828 (Apple's native @2x split status bar!) instead of @3x Split1125!
        NSArray<NSString *> *candidates = @[
            @"_UIStatusBarVisualProvider_Split828",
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
- (id)visualProvider;
@end

@interface SBIconListGridLayoutConfiguration : NSObject
- (NSUInteger)numberOfPortraitRows;
@end

static void KZSBRecordDiag(_UIStatusBar *sb) {
    NSString *bundleID = [NSBundle mainBundle].bundleIdentifier ?: @"";
    if (![bundleID isEqualToString:@"com.apple.springboard"]) return;
    NSTimeInterval now = CACurrentMediaTime();
    if (now - gLastDiagWriteTime < 2.5) return;
    gLastDiagWriteTime = now;

    @try {
        id vp = [sb respondsToSelector:@selector(visualProvider)] ? [sb visualProvider] : nil;
        NSString *vpName = vp ? NSStringFromClass([vp class]) : @"nil";
        NSString *nsStr = @"?";
        double cr = -1.0;
        if (vp) {
            Class vpCls = [vp class];
            if ([vpCls respondsToSelector:@selector(notchSize)]) {
                CGSize (*fn)(id, SEL) = (CGSize (*)(id, SEL))objc_msgSend;
                CGSize ns = fn(vpCls, @selector(notchSize));
                nsStr = [NSString stringWithFormat:@"%.0fx%.0f", ns.width, ns.height];
            }
            if ([vpCls respondsToSelector:@selector(cornerRadius)]) {
                double (*crFn)(id, SEL) = (double (*)(id, SEL))objc_msgSend;
                cr = crFn(vpCls, @selector(cornerRadius));
            }
        }
        NSString *info = [NSString stringWithFormat:
            @"vp=%@\nns=%@ cr=%.0f\nsb=%.0f,%.0f,%.0f,%.0f\nscreen=%.0fx%.0f@%.0f",
            vpName, nsStr, cr,
            sb.frame.origin.x, sb.frame.origin.y, sb.frame.size.width, sb.frame.size.height,
            [UIScreen mainScreen].bounds.size.width,
            [UIScreen mainScreen].bounds.size.height,
            [UIScreen mainScreen].nativeScale];

        CFPreferencesSetAppValue((__bridge CFStringRef)kKZDiagKey,
                                 (__bridge CFPropertyListRef)info,
                                 (__bridge CFStringRef)kKZPrefsDomain);
        CFPreferencesAppSynchronize((__bridge CFStringRef)kKZPrefsDomain);
    } @catch (__unused NSException *e) {}
}

#pragma mark - Native iPhone X/XR (@2x Split828) Provider Selection — ZERO transform hacks, ZERO flicker!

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
    KZSBRecordDiag(self);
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

+ (double)cornerRadius {
    return 30.0;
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

#pragma mark - Proven Little16 Native Split Calibration (375x667 @2x iPhone 7/8)

%group CalibrateFixedSplit

%hook _UIStatusBarVisualProvider_FixedSplit

+ (double)height {
    return 20.0;
}

+ (CGSize)notchSize {
    CGSize size = %orig;
    return CGSizeMake(MAX(120.0, size.width - 30.0), MAX(12.0, size.height - 10.0));
}

- (NSDirectionalEdgeInsets)leadingEdgeInsets {
    NSDirectionalEdgeInsets insets = %orig;
    insets.top += 5.0;
    insets.bottom -= 5.0;
    return insets;
}

- (NSDirectionalEdgeInsets)trailingEdgeInsets {
    NSDirectionalEdgeInsets insets = %orig;
    insets.top += 5.0;
    insets.bottom -= 5.0;
    return insets;
}

%end

%end

%group CalibrateSplit828

%hook _UIStatusBarVisualProvider_Split828

+ (double)leadingCenteringOffset {
    return %orig + 26.0;
}

+ (double)pillCenteringOffset {
    return %orig - 20.0;
}

%end

%end

%group CalibrateSplit1125

%hook _UIStatusBarVisualProvider_Split1125

+ (double)height {
    return 20.0;
}

+ (CGSize)notchSize {
    CGSize size = %orig;
    return CGSizeMake(MAX(120.0, size.width - 30.0), MAX(12.0, size.height - 10.0));
}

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

%hook _UIStatusBarDataBatteryEntry

- (NSString *)detailString {
    return @"";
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
        if (NSClassFromString(@"_UIStatusBarVisualProvider_iOS")) {
            %init(HookVPiOS);
        }
        if (NSClassFromString(@"_UIStatusBarVisualProvider_Phone")) {
            %init(HookVPPhone);
        }
        if (NSClassFromString(@"_UIStatusBarVisualProvider_Split")) {
            %init(HookVPSplit);
        }
        BOOL hasFixedSplit = (NSClassFromString(@"_UIStatusBarVisualProvider_FixedSplit") != Nil);
        if (hasFixedSplit) {
            %init(CalibrateFixedSplit);
        }
        if (NSClassFromString(@"_UIStatusBarVisualProvider_Split828")) {
            %init(CalibrateSplit828);
        }
        if (!hasFixedSplit && NSClassFromString(@"_UIStatusBarVisualProvider_Split1125")) {
            %init(CalibrateSplit1125);
        }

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
