TARGET := iphone:clang:16.5:16.0
ARCHS := arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME := AppDataDPI

AppDataDPI_FILES := Tweak.xm
AppDataDPI_CFLAGS := -fobjc-arc
AppDataDPI_FRAMEWORKS := UIKit Foundation QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk
