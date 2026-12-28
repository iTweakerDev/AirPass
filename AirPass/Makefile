TARGET := iphone:clang:16.5:14.0
ARCHS = arm64 arm64e
INSTALL_TARGET_PROCESSES = SpringBoard Passbook PassbookUIService

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AirPass
AirPass_FILES = Tweak.x Cards.x
AirPass_CFLAGS = -fobjc-arc
AirPass_FRAMEWORKS = UIKit PhotosUI

include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += Prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
