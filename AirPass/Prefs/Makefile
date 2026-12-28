include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = AirPassPrefs
AirPassPrefs_FILES = PTRootListController.m PTShared.m PTLibraryController.m
AirPassPrefs_CFLAGS = -fobjc-arc
AirPassPrefs_FRAMEWORKS = UIKit UniformTypeIdentifiers
AirPassPrefs_PRIVATE_FRAMEWORKS = Preferences
AirPassPrefs_LIBRARIES = z
AirPassPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
