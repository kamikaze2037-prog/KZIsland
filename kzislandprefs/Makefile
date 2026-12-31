TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = KZIslandPrefs

KZIslandPrefs_FILES = KZIRootListController.m
KZIslandPrefs_FRAMEWORKS = UIKit Foundation CoreGraphics
KZIslandPrefs_PRIVATE_FRAMEWORKS = Preferences
KZIslandPrefs_INSTALL_PATH = /Library/PreferenceBundles
KZIslandPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -DDISABLE_ROOTLESS_COMPAT_WARNING

include $(THEOS_MAKE_PATH)/bundle.mk

internal-stage::
	$(ECHO_NOTHING)mkdir -p $(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/PreferenceLoader/Preferences$(ECHO_END)
	$(ECHO_NOTHING)cp entry.plist $(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/PreferenceLoader/Preferences/KZIslandPrefs.plist$(ECHO_END)
