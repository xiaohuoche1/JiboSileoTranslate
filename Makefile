TARGET = iphone:clang:latest:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME ?= rootless
INSTALL_TARGET_PROCESSES = Sileo
ifeq ($(THEOS_PACKAGE_DEBUG),0)
FINALPACKAGE = 1
DEBUG = 0
endif
ifneq ($(shell command -v xcrun 2>/dev/null),)
TARGET_CODESIGN = /usr/bin/codesign
TARGET_CODESIGN_FLAGS = --force --sign - --timestamp=none --identifier com.jiboteng.sileotranslate
endif
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = JiboSileoTranslate
JiboSileoTranslate_FILES = Sources/Tweak.m Sources/JBSReader.m Sources/JBSSettings.m Engine/JBSTranslator.m
JiboSileoTranslate_FRAMEWORKS = Foundation UIKit CoreFoundation QuartzCore
JiboSileoTranslate_CFLAGS = -fobjc-arc -fobjc-exceptions -Wall -Wextra -Werror -Wno-deprecated-declarations
BUNDLE_NAME = JBSTPrefs
JBSTPrefs_FILES = Prefs/Prefs.m Sources/JBSSettings.m
JBSTPrefs_RESOURCE_DIRS = Prefs/Resources
JBSTPrefs_INSTALL_PATH = /Library/PreferenceBundles
JBSTPrefs_FRAMEWORKS = Foundation UIKit CoreFoundation Preferences
JBSTPrefs_LDFLAGS = -F$(THEOS_PROJECT_DIR)/Prefs/FrameworkStubs
JBSTPrefs_CFLAGS = -fobjc-arc -fobjc-exceptions -Wall -Wextra -Werror -Wno-deprecated-declarations
ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
JiboSileoTranslate_LIBRARIES += roothide
JBSTPrefs_LIBRARIES += roothide
else ifneq ($(THEOS_PACKAGE_SCHEME),rootless)
$(error Select rootless or roothide)
endif
include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/bundle.mk

# Seal the complete resource-bearing bundle, not only its Mach-O executable.
after-stage::
	@if command -v xcrun >/dev/null 2>&1; then /usr/bin/codesign --force --sign - --timestamp=none --identifier com.jiboteng.sileotranslate.prefs "$(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/PreferenceBundles/JBSTPrefs.bundle"; fi
