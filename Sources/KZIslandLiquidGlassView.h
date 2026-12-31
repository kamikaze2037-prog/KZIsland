#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, KZGlassPreset) {
    KZGlassPresetHidden = 0,       // Solid OLED / Flashlight black (caller handles solid bg)
    KZGlassPresetDarkLiquid = 1,   // Crystal-clear iOS 26 Dark Liquid Glass + bezel lensing
    KZGlassPresetLightLiquid = 2,  // Airy iOS 26 Light Liquid Glass + bright prismatic rim
    KZGlassPresetTitanium = 3,     // Smoked titanium glass + metallic specular rim
    KZGlassPresetNeon = 4,         // Tinted refractive glass + dynamic accent rim
    KZGlassPresetMinimal = 5,      // Ultra-sheer clear glass without heavy rim
};

@interface KZIslandLiquidGlassView : UIView

@property (nonatomic, assign, readonly) KZGlassPreset preset;
@property (nonatomic, assign) CGFloat cornerRadius;
@property (nonatomic, assign) BOOL compactBubble; // Slightly thinner rim for detached camera dot

- (void)applyPreset:(KZGlassPreset)preset accentColor:(UIColor *)accentColor;
- (void)syncWithContainerAnimation:(CAAnimation *)boundsAnim;

@end
