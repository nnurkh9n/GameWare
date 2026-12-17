# Theos build for the GameWare core dylib (target: CounterFlame).
#
# Produces .theos/obj/arm64/GameWare.dylib, injected into
# Payload/CounterFlame.app/Frameworks/GameWare.dylib.

ARCHS = arm64
TARGET = iphone:clang:16.5:15.0
INSTALL_TARGET_PROCESSES = CounterFlame

include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = GameWare

GameWare_FILES = \
	src/GWRuntime.mm \
	src/GWConfig.mm \
	src/GWIl2Cpp.mm \
	src/GWFeatures.mm \
	src/GWMenu.mm \
	src/GWSkinCatalogGenerated.mm \
	src/GWSkinAtlas.mm \
	src/GWDevice.mm \
	src/GWMain.mm

GameWare_CFLAGS = -fobjc-arc -std=c++17 -O2 -Wall
GameWare_CCFLAGS = -fobjc-arc -std=c++17 -O2
GameWare_FRAMEWORKS = Foundation UIKit QuartzCore
GameWare_LDFLAGS = -undefined dynamic_lookup -Wl,-not_for_dyld_shared_cache

include $(THEOS_MAKE_PATH)/library.mk
