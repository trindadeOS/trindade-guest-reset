ARCHS = arm64
TARGET = iphone:clang:16.5:14.0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = TrindadeGuestReset
TrindadeGuestReset_FILES = TrindadeGuestReset.m
TrindadeGuestReset_CFLAGS = -fobjc-arc -Wall -Wextra
TrindadeGuestReset_FRAMEWORKS = UIKit Foundation Security

include $(THEOS_MAKE_PATH)/tweak.mk
