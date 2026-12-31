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
- (Class)_visualProviderClass;
- (void)_setVisualProviderClass:(Class)cls;
- (UIScreen *)_effectiveTargetScreen;
@end

@interface SBIconListGridLayoutConfiguration : NSObject
- (NSUInteger)numberOfPortraitRows;
@end

#pragma mark - iPhone X Split Status Bar Selection (iOS 15.8.8 Real Entry Points!)

%group StatusBarXCore

%hook _UIStatusBar

// CRITICAL FIX for iPhone 7 (nativeScale 2.0) vs Split58/54/1125 (referenceScreenScale 3.0):
// Without this, UIKitCore scales the entire status bar by 3.0 / 2.0 = 1.5x,
// clipping the clock off the left edge and Wi-Fi/Battery off the right edge!
+ (double)_effectiveScaleForVisualProviderClass:(Class)cls targetScreen:(UIScreen *)screen {
    if (KZSBIsPhoneScreen(screen)) {
        return 1.0;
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

+ (double)referenceScreenScale {
    return 2.0;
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
+ (double)height { return 22.0; }
+ (CGSize)notchSize { return KZSBCalibrateNotchSize(%orig); }
+ (CGSize)pillSize { return CGSizeMake(48.0, 18.0); }
%end
%end

%group CalibrateSplit54
%hook _UIStatusBarVisualProvider_Split54
+ (BOOL)scalesWithScreenNativeScale { return NO; }
+ (double)height { return 22.0; }
+ (CGSize)notchSize { return KZSBCalibrateNotchSize(%orig); }
+ (CGSize)pillSize { return CGSizeMake(48.0, 18.0); }
%end
%end

%group CalibrateSplit1125
%hook _UIStatusBarVisualProvider_Split1125
+ (BOOL)scalesWithScreenNativeScale { return NO; }
+ (double)height { return 22.0; }
+ (CGSize)notchSize { return KZSBCalibrateNotchSize(%orig); }
+ (CGSize)pillSize { return CGSizeMake(48.0, 18.0); }
%end
%end

%group CalibrateSplit61
%hook _UIStatusBarVisualProvider_Split61
+ (BOOL)scalesWithScreenNativeScale { return NO; }
+ (double)height { return 22.0; }
+ (CGSize)notchSize { return KZSBCalibrateNotchSize(%orig); }
+ (CGSize)pillSize { return CGSizeMake(48.0, 18.0); }
%end
%end

%group CalibrateSplit1170
%hook _UIStatusBarVisualProvider_Split1170
+ (BOOL)scalesWithScreenNativeScale { return NO; }
+ (double)height { return 22.0; }
+ (CGSize)notchSize { return KZSBCalibrateNotchSize(%orig); }
+ (CGSize)pillSize { return CGSizeMake(48.0, 18.0); }
%end
%end

%group CalibrateSplit108
%hook _UIStatusBarVisualProvider_Split108
+ (BOOL)scalesWithScreenNativeScale { return NO; }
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
        }
    }
}
