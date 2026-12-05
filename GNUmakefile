# Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
# SPDX-License-Identifier: MIT

include $(GNUSTEP_MAKEFILES)/common.make

APP_NAME = Browser
Browser_OBJC_FILES = \
	Source/main.m \
	Source/BrowserWindowController.m \
	Source/BrowserTab.m \
	Source/WebApp.m

# Builds against WebKit.framework installed in /System/Library/Frameworks.
ADDITIONAL_OBJCFLAGS += -fblocks -Wall

ADDITIONAL_GUI_LIBS += -lWebKit
Browser_LIBRARIES_DEPEND_UPON += -lgnustep-gui -lgnustep-base -lBlocksRuntime
# gnustep-config asks for -lBlocksRuntime, and NextBSD has the blocks
# runtime as libsystem_blocks with a libBlocksRuntime.so link for linking
# only in /Developer/Link (NextBSD-gnustep), which isn't on the default
# library path (nextbsd/nextbsd-gnustep#7). loginwindow does the same.
ADDITIONAL_LIB_DIRS += -L/Developer/Link

# Application icon: one TIFF holding 48, 64, 128 and 256 pixel versions.
Browser_APPLICATION_ICON = Browser.tiff
Browser_RESOURCE_FILES = Resources/Browser.tiff Resources/Browser.help

include $(GNUSTEP_MAKEFILES)/application.make
