#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>

@interface KZIRootListController : PSListController
- (void)respring;
- (void)resetDefaults;
@end

@interface KZIAppearanceController : PSListController
@end

@interface KZIActivitiesController : PSListController
@end

@interface KZIGesturesController : PSListController
@end
