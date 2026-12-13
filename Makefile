ARCHS ?= armv7
TARGET ?= iphone:clang:7.1:7.1
THEOS_PLATFORM_DEB_COMPRESSION_TYPE = gzip

ifneq ($(filter armv7 armv7s,$(ARCHS)),)
  ADDITIONAL_LDFLAGS += -Wl,-ld_classic
endif

include $(THEOS)/makefiles/common.mk

TOOL_NAME = legacycamd
APPLICATION_NAME = LegacyCam
BUNDLE_NAME = LegacyCamPrefs
TWEAK_NAME = LegacyCamSpringBoard

legacycamd_FILES = LegacyCamToolMain.m LegacyCamDaemon.m HTTPServer.m LCCameraManager.m FlashManager.m LCConfigManager.m LCStatusManager.m LCRoutes.m LCPowerManager.m LCPreferences.m LCCaptureDevice.m LCLog.m
legacycamd_FRAMEWORKS = Foundation UIKit CoreGraphics AVFoundation CoreMedia CoreVideo CoreImage
legacycamd_CFLAGS = -fobjc-arc -fmodules-cache-path=.theos/ModuleCache
legacycamd_CODESIGN_FLAGS = -SLegacyCam.entitlements

LegacyCam_FILES = main.m LCAppDelegate.m LCRootViewController.m LegacyCamDaemon.m HTTPServer.m LCCameraManager.m FlashManager.m LCConfigManager.m LCStatusManager.m LCRoutes.m LCPowerManager.m LCPreferences.m LCCaptureDevice.m LCLog.m
LegacyCam_FRAMEWORKS = Foundation UIKit CoreGraphics AVFoundation CoreMedia CoreVideo CoreImage
LegacyCam_CFLAGS = -fobjc-arc -fmodules-cache-path=.theos/ModuleCache
LegacyCam_CODESIGN_FLAGS = -SLegacyCam.entitlements
LegacyCam_RESOURCE_DIRS = Resources

LegacyCamSpringBoard_FILES = LegacyCamSpringBoardHost.m HTTPServer.m LCCameraManager.m FlashManager.m LCConfigManager.m LCStatusManager.m LCRoutes.m LCPowerManager.m LCPreferences.m LCCaptureDevice.m LCLog.m
LegacyCamSpringBoard_FRAMEWORKS = Foundation UIKit CoreGraphics AVFoundation CoreMedia CoreVideo CoreImage
LegacyCamSpringBoard_CFLAGS = -fobjc-arc -fmodules-cache-path=.theos/ModuleCache
LegacyCamSpringBoard_CODESIGN_FLAGS = -SLegacyCam.entitlements

LegacyCamPrefs_FILES = LegacyCamPrefs/LegacyCamPrefsRootListController.m
LegacyCamPrefs_INSTALL_PATH = /Library/PreferenceBundles
LegacyCamPrefs_FRAMEWORKS = UIKit
LegacyCamPrefs_CFLAGS = -fobjc-arc -fmodules-cache-path=.theos/ModuleCache
LegacyCamPrefs_LDFLAGS = -undefined dynamic_lookup
LegacyCamPrefs_RESOURCE_DIRS = LegacyCamPrefs/Resources

include $(THEOS_MAKE_PATH)/tool.mk
include $(THEOS_MAKE_PATH)/application.mk
include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/bundle.mk

.PHONY: clean-stage copy-last-package package-ios6 package-ios7 package-ios11 package-ios12 package-iphone5 package-all release-ios6 release-ios7 release-ios11 release-ios12 release-iphone5 release-all

clean-stage:
	rm -rf "$(THEOS_STAGING_DIR)" "$(_THEOS_STAGING_TMP)"

copy-last-package:
	@last_package="$$(cat .theos/last_package)"; \
	base_name="$${last_package##*/}"; \
	base_name="$${base_name%.deb}"; \
	if [ -z "$(PACKAGE_LABEL)" ]; then \
		echo "PACKAGE_LABEL is required"; \
		exit 1; \
	fi; \
	cp "$$last_package" "packages/$${base_name}_$(PACKAGE_LABEL).deb"; \
	echo "Copied packages/$${base_name}_$(PACKAGE_LABEL).deb"

package-ios6:
	$(MAKE) clean ARCHS=armv7 TARGET=iphone:clang:6.1:6.1
	$(MAKE) clean-stage ARCHS=armv7 TARGET=iphone:clang:6.1:6.1
	$(MAKE) all package ARCHS=armv7 TARGET=iphone:clang:6.1:6.1

package-ios7:
	$(MAKE) clean ARCHS=armv7 TARGET=iphone:clang:7.1:7.1
	$(MAKE) clean-stage ARCHS=armv7 TARGET=iphone:clang:7.1:7.1
	$(MAKE) all package ARCHS=armv7 TARGET=iphone:clang:7.1:7.1

package-ios11:
	$(MAKE) clean ARCHS=arm64 TARGET=iphone:clang:16.5:11.0
	$(MAKE) clean-stage ARCHS=arm64 TARGET=iphone:clang:16.5:11.0
	$(MAKE) all package ARCHS=arm64 TARGET=iphone:clang:16.5:11.0

package-ios12:
	$(MAKE) clean ARCHS=arm64 TARGET=iphone:clang:latest:12.0
	$(MAKE) clean-stage ARCHS=arm64 TARGET=iphone:clang:latest:12.0
	$(MAKE) all package ARCHS=arm64 TARGET=iphone:clang:latest:12.0

package-iphone5:
	$(MAKE) clean ARCHS=armv7s TARGET=iphone:clang:7.1:7.1
	$(MAKE) clean-stage ARCHS=armv7s TARGET=iphone:clang:7.1:7.1
	$(MAKE) all package ARCHS=armv7s TARGET=iphone:clang:7.1:7.1

package-all:
	$(MAKE) package-ios6
	$(MAKE) copy-last-package PACKAGE_LABEL=ios6-armv7
	$(MAKE) package-ios7
	$(MAKE) copy-last-package PACKAGE_LABEL=ios7-armv7
	$(MAKE) package-ios12
	$(MAKE) copy-last-package PACKAGE_LABEL=ios12-arm64

# Release wrappers must clear the debug schema inherited from the outer Theos make.
RELEASE_FLAGS = FINALPACKAGE=1 DEBUG=0 THEOS_SCHEMA= PACKAGE_BUILDNAME=

ifneq ($(LC_FIRMWARE_MIN),)
before-package:: $(THEOS_STAGING_DIR)/DEBIAN/control
	@sed 's/^Depends: .*/&, firmware (>= $(LC_FIRMWARE_MIN)), firmware (<< $(LC_FIRMWARE_MAX))/' "$<" > "$<.tmp"
	@mv "$<.tmp" "$<"
endif

release-ios6:
	$(MAKE) clean clean-stage $(RELEASE_FLAGS) ARCHS=armv7 TARGET=iphone:clang:6.1:6.1
	$(MAKE) all package $(RELEASE_FLAGS) ARCHS=armv7 TARGET=iphone:clang:6.1:6.1 LC_FIRMWARE_MIN=6.1.3 LC_FIRMWARE_MAX=7.0

release-ios7:
	$(MAKE) clean clean-stage $(RELEASE_FLAGS) ARCHS=armv7 TARGET=iphone:clang:7.1:7.1
	$(MAKE) all package $(RELEASE_FLAGS) ARCHS=armv7 TARGET=iphone:clang:7.1:7.1 LC_FIRMWARE_MIN=7.1.2 LC_FIRMWARE_MAX=8.0

release-ios11:
	$(MAKE) clean clean-stage $(RELEASE_FLAGS) ARCHS=arm64 TARGET=iphone:clang:16.5:11.0
	$(MAKE) all package $(RELEASE_FLAGS) ARCHS=arm64 TARGET=iphone:clang:16.5:11.0 LC_FIRMWARE_MIN=11.0 LC_FIRMWARE_MAX=13.0

release-ios12:
	$(MAKE) clean clean-stage $(RELEASE_FLAGS) ARCHS=arm64 TARGET=iphone:clang:16.5:12.0
	$(MAKE) all package $(RELEASE_FLAGS) ARCHS=arm64 TARGET=iphone:clang:16.5:12.0 LC_FIRMWARE_MIN=12.0 LC_FIRMWARE_MAX=13.0

release-iphone5:
	$(MAKE) clean clean-stage $(RELEASE_FLAGS) ARCHS=armv7s TARGET=iphone:clang:7.1:7.1
	$(MAKE) all package $(RELEASE_FLAGS) ARCHS=armv7s TARGET=iphone:clang:7.1:7.1 LC_FIRMWARE_MIN=7.1.2 LC_FIRMWARE_MAX=8.0

release-all:
	$(MAKE) release-ios6
	$(MAKE) copy-last-package PACKAGE_LABEL=ios6-armv7
	$(MAKE) release-ios7
	$(MAKE) copy-last-package PACKAGE_LABEL=ios7-armv7
	$(MAKE) release-ios11
	$(MAKE) copy-last-package PACKAGE_LABEL=ios11-12-arm64
