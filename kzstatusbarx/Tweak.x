#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>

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
            @"_UIStatusBarVisualProvider_Split61",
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

@interface SBIconListGridLayoutConfiguration : NSObject
- (NSUInteger)numberOfPortraitRows;
@end

#pragma mark - iPhone X Split Status Bar (System-wide)

%group StatusBarX

%hook _UIStatusBarVisualProvider_iOS

+ (Class)class {
    Class target = KZSBTargetSplitClass();
    return target ?: %orig;
}

%end

%end

#pragma mark - Compact Calibration for iPhone 7 (375pt width, 20pt status bar)

%group CalibrateSplit58

%hook _UIStatusBarVisualProvider_Split58

+ (double)height {
    return 20.0;
}

+ (CGSize)notchSize {
    CGSize orig = %orig;
    CGFloat w = (orig.width > 170.0) ? 168.0 : orig.width;
    return CGSizeMake(w, 18.0);
}

+ (CGSize)pillSize {
    return CGSizeMake(48.0, 18.0);
}

%end

%end

%group CalibrateSplit54

%hook _UIStatusBarVisualProvider_Split54

+ (double)height {
    return 20.0;
}

+ (CGSize)notchSize {
    CGSize orig = %orig;
    CGFloat w = (orig.width > 170.0) ? 168.0 : orig.width;
    return CGSizeMake(w, 18.0);
}

+ (CGSize)pillSize {
    return CGSizeMake(48.0, 18.0);
}

%end

%end

%group CalibrateSplit61

%hook _UIStatusBarVisualProvider_Split61

+ (double)height {
    return 20.0;
}

+ (CGSize)notchSize {
    CGSize orig = %orig;
    CGFloat w = (orig.width > 170.0) ? 168.0 : orig.width;
    return CGSizeMake(w, 18.0);
}

+ (CGSize)pillSize {
    return CGSizeMake(48.0, 18.0);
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

        if (!NSClassFromString(@"_UIStatusBarVisualProvider_iOS") || !KZSBTargetSplitClass()) {
            return;
        }

        %init(StatusBarX);

        if (NSClassFromString(@"_UIStatusBarVisualProvider_Split58")) {
            %init(CalibrateSplit58);
        }
        if (NSClassFromString(@"_UIStatusBarVisualProvider_Split54")) {
            %init(CalibrateSplit54);
        }
        if (NSClassFromString(@"_UIStatusBarVisualProvider_Split61")) {
            %init(CalibrateSplit61);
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
