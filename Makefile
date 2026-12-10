export PACKAGE_VERSION := 4.3

ifeq ($(THEOS_DEVICE_SIMULATOR),1)
ARCHS := arm64 x86_64
TARGET := simulator:clang:latest:15.0
FWK_DIR := Frameworks/_Simulator
# Ad-hoc signatures are enough for the simulator and need no developer identity.
export TARGET_CODESIGN_FLAGS := --sign -
else
ARCHS := arm64 arm64e
TARGET := iphone:clang:latest:15.0
INSTALL_TARGET_PROCESSES := SpringBoard
FWK_DIR := Frameworks
endif

include $(THEOS)/makefiles/common.mk

SUBPROJECTS += TVZPrefs
SUBPROJECTS += CCTouchViz

include $(THEOS_MAKE_PATH)/aggregate.mk

TWEAK_NAME := TouchViz

TouchViz_USE_MODULES := 0

TouchViz_FILES += $(wildcard TVZPrefs/*.mm)
TouchViz_FILES += $(wildcard TVZQuickPath/*.swift)
TouchViz_FILES += $(wildcard LNTouchVisualizer/Private/*.m)
TouchViz_FILES += TouchViz.xm

ifeq ($(THEOS_DEVICE_SIMULATOR),1)
TouchViz_FILES += libroot/dyn.c
endif

ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
TouchViz_FILES += libroot/dyn.c
TouchViz_LIBRARIES += roothide
endif

TouchViz_CFLAGS += -fobjc-arc
TouchViz_CFLAGS += -I.
TouchViz_CFLAGS += -ILNTouchVisualizer
TouchViz_CFLAGS += -ILNTouchVisualizer/Private
TouchViz_CFLAGS += -DPACKAGE_VERSION=\"$(PACKAGE_VERSION)\"

TouchViz_CCFLAGS += -Wno-unused-variable
TouchViz_CCFLAGS += -Wno-unused-function

TouchViz_LDFLAGS += -F$(FWK_DIR)

# RevealServer is looked up next to the tweak (devkit/sim-install.sh) or in the shared Simject directory.
ifeq ($(THEOS_DEVICE_SIMULATOR),1)
TouchViz_LDFLAGS += -rpath @loader_path -rpath /opt/simject
endif

TouchViz_SWIFT_BRIDGING_HEADER += TouchViz-Bridging-Header.h
TouchViz_PRIVATE_FRAMEWORKS += FrontBoardServices

ifeq ($(THEOS_DEVICE_SIMULATOR),1)
TouchViz_EXTRA_FRAMEWORKS += RevealServer
endif

include $(THEOS_MAKE_PATH)/tweak.mk

export DEBUG
before-all::
	devkit/standardize-entitlements.sh

ifeq ($(THEOS_DEVICE_SIMULATOR),1)
.PHONY: sim-install
sim-install: all
	devkit/sim-install.sh "$(THEOS_OBJ_DIR)"
endif
