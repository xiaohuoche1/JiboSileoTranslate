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
JiboSileoTranslate_FILES = Sources/Tweak.m Sources/JBSReader.m Engine/JBSTranslator.m
JiboSileoTranslate_FRAMEWORKS = Foundation UIKit QuartzCore
JiboSileoTranslate_CFLAGS = -fobjc-arc -fobjc-exceptions -Wall -Wextra -Werror -Wno-deprecated-declarations
ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
JiboSileoTranslate_LIBRARIES += roothide
else ifneq ($(THEOS_PACKAGE_SCHEME),rootless)
$(error Select rootless or roothide)
endif
include $(THEOS_MAKE_PATH)/tweak.mk
