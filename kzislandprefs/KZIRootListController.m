#import "KZIRootListController.h"
#import <CoreFoundation/CoreFoundation.h>
#import <spawn.h>
#import <objc/message.h>
#import <dlfcn.h>

#if __has_include(<roothide.h>)
#include <roothide.h>
#else
#define jbroot(x) (x)
#endif

extern char **environ;

static NSString *const kKZPrefsDomain = @"com.kz.kzisland";
static NSString *const kKZPrefsNotify = @"com.kz.kzisland/ReloadPrefs";

static void KZPostPrefsChanged(void) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kKZPrefsDomain);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)kKZPrefsNotify,
                                         NULL, NULL, YES);
}

static id KZReadPref(PSSpecifier *specifier) {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return [specifier propertyForKey:@"default"];
    CFPreferencesAppSynchronize((__bridge CFStringRef)kKZPrefsDomain);
    CFPropertyListRef value = CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                                        (__bridge CFStringRef)kKZPrefsDomain);
    if (value) {
        return (__bridge_transfer id)value;
    }
    return [specifier propertyForKey:@"default"];
}

static void KZWritePref(id value, PSSpecifier *specifier) {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return;
    CFPreferencesSetAppValue((__bridge CFStringRef)key,
                             (__bridge CFPropertyListRef)value,
                             (__bridge CFStringRef)kKZPrefsDomain);
    KZPostPrefsChanged();
}

static void KZPerformRespring(void) {
    // Prefer FrontBoardServices SBSRelaunchAction (works cleanly on RootHide/Dopamine iOS 15)
    dlopen("/System/Library/PrivateFrameworks/FrontBoardServices.framework/FrontBoardServices", RTLD_LAZY);
    dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices", RTLD_LAZY);

    Class fbsClass = NSClassFromString(@"FBSSystemService");
    Class actionClass = NSClassFromString(@"SBSRelaunchAction");
    if (fbsClass && actionClass &&
        [fbsClass respondsToSelector:@selector(sharedService)] &&
        [actionClass respondsToSelector:@selector(actionWithReason:options:targetURL:)]) {
        id service = [fbsClass performSelector:@selector(sharedService)];
        id (*actionFn)(id, SEL, id, NSUInteger, id) = (id (*)(id, SEL, id, NSUInteger, id))objc_msgSend;
        id action = actionFn(actionClass, @selector(actionWithReason:options:targetURL:), @"KZIsland Respring", 4, nil);
        if (service && action && [service respondsToSelector:@selector(sendActions:withResult:)]) {
            void (*sendFn)(id, SEL, id, id) = (void (*)(id, SEL, id, id))objc_msgSend;
            sendFn(service, @selector(sendActions:withResult:), [NSSet setWithObject:action], nil);
            return;
        }
    }

    // Fallback to sbreload inside jbroot
    const char *sbreloadPath = jbroot("/usr/bin/sbreload");
    pid_t pid = 0;
    const char *args[] = {sbreloadPath, NULL};
    if (posix_spawn(&pid, sbreloadPath, NULL, NULL, (char *const *)args, environ) != 0) {
        const char *killallPath = jbroot("/usr/bin/killall");
        const char *kargs[] = {killallPath, "-9", "SpringBoard", NULL};
        posix_spawn(&pid, killallPath, NULL, NULL, (char *const *)kargs, environ);
    }
}

@implementation KZIRootListController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    UIBarButtonItem *respringBtn = [[UIBarButtonItem alloc] initWithTitle:@"Respring"
                                                                    style:UIBarButtonItemStylePlain
                                                                   target:self
                                                                   action:@selector(respring)];
    self.navigationItem.rightBarButtonItem = respringBtn;
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    return KZReadPref(specifier);
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    KZWritePref(value, specifier);
}

- (void)respring {
    KZPerformRespring();
}

- (void)resetDefaults {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Đặt lại mặc định?"
                                                                   message:@"Tất cả tuỳ chỉnh của KZIsland sẽ được đưa về thông số tối ưu cho iPhone 7."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Đặt lại" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        CFStringRef domain = (__bridge CFStringRef)kKZPrefsDomain;
        CFArrayRef keys = CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        if (keys) {
            NSArray *keyArr = (__bridge_transfer NSArray *)keys;
            for (NSString *key in keyArr) {
                CFPreferencesSetAppValue((__bridge CFStringRef)key, NULL, domain);
            }
        }
        KZPostPrefsChanged();
        [self reloadSpecifiers];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

@implementation KZIAppearanceController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Appearance" target:self];
    }
    return _specifiers;
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    return KZReadPref(specifier);
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    KZWritePref(value, specifier);
}

@end

@implementation KZIActivitiesController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Activities" target:self];
    }
    return _specifiers;
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    return KZReadPref(specifier);
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    KZWritePref(value, specifier);
}

@end

@implementation KZIGesturesController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Gestures" target:self];
    }
    return _specifiers;
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    return KZReadPref(specifier);
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    KZWritePref(value, specifier);
}

@end
