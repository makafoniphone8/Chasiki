TARGET := iphone:clang:16.5:16.0
ARCHS = arm64
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ClockStretch
ClockStretch_FILES = Tweak.xm
ClockStretch_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
ClockStretch_FRAMEWORKS = UIKit QuartzCore CoreText CoreGraphics

include $(THEOS_MAKE_PATH)/tweak.mk
