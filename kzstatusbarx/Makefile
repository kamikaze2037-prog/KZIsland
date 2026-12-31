TARGET := iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= roothide
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = KZStatusBarX

KZStatusBarX_FILES = Tweak.x
KZStatusBarX_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -DDISABLE_ROOTLESS_COMPAT_WARNING
KZStatusBarX_FRAMEWORKS = UIKit Foundation CoreGraphics

include $(THEOS_MAKE_PATH)/tweak.mk
