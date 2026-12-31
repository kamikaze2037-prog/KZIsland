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
static NSString *const kKZRespringNotify = @"com.kz.kzisland/Respring";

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

static void KZSpawnCommand(const char *path, char *const argv[]) {
    if (!path || path[0] == '\0') return;
    pid_t pid = 0;
    posix_spawn(&pid, path, NULL, NULL, argv, environ);
}

static void KZPerformRespring(void) {
    // 1. Primary path (works on RootHide/Dopamine even when Settings lacks FBSSystemService entitlements):
    //    Post Darwin notification handled directly inside SpringBoard (KZIsland.dylib).
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)kKZRespringNotify,
                                         NULL, NULL, YES);

    // 2. Fallback path if SpringBoard hasn't restarted within 0.45s (e.g. tweak disabled in Settings).
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)),
                   dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        const char *sbreloadPath = jbroot("/usr/bin/sbreload");
        const char *sargs[] = {sbreloadPath, NULL};
        pid_t pid = 0;
        if (posix_spawn(&pid, sbreloadPath, NULL, NULL, (char *const *)sargs, environ) == 0) {
            return;
        }
        const char *varJbSBReload = "/var/jb/usr/bin/sbreload";
        const char *vargs[] = {varJbSBReload, NULL};
        if (posix_spawn(&pid, varJbSBReload, NULL, NULL, (char *const *)vargs, environ) == 0) {
            return;
        }
        const char *killallPath = jbroot("/usr/bin/killall");
        const char *kargs[] = {killallPath, "-9", "SpringBoard", NULL};
        KZSpawnCommand(killallPath, (char *const *)kargs);
    });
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

- (void)showStatusBarDiag {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kKZPrefsDomain);
    CFPropertyListRef raw = CFPreferencesCopyAppValue(CFSTR("debugStatusBarInfo"),
                                                      (__bridge CFStringRef)kKZPrefsDomain);
    NSString *info = @"Chưa có dữ liệu. Hãy về Màn hình chính rồi mở lại mục này.";
    if (raw) {
        id obj = (__bridge_transfer id)raw;
        if ([obj isKindOfClass:[NSString class]] && [(NSString *)obj length] > 0) {
            info = (NSString *)obj;
        }
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Thông số StatusBar X"
                                                                   message:info
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Sao chép" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [UIPasteboard generalPasteboard].string = info;
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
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
