THEOS_PACKAGE_SCHEME ?= roothide
TARGET := iphone:clang:16.5:15.0
INSTALL_TARGET_PROCESSES = SpringBoard
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = KZIsland

KZIsland_FILES = \
	Sources/Tweak.x \
	Sources/KZIslandPrefs.m \
	Sources/KZIslandAudioVisualizer.m \
	Sources/KZIslandProgressBar.m \
	Sources/KZIslandWindow.m \
	Sources/KZIslandFlashlightView.m \
	Sources/KZIslandLiquidGlassView.m \
	Sources/KZIslandPillView.m \
	Sources/KZIslandController.m

KZIsland_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-function -DDISABLE_ROOTLESS_COMPAT_WARNING
KZIsland_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore AVFoundation AudioToolbox

include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += kzislandprefs
include $(THEOS_MAKE_PATH)/aggregate.mk
