# Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
# SPDX-License-Identifier: MIT

include $(GNUSTEP_MAKEFILES)/common.make

APP_NAME = Browser
Browser_OBJC_FILES = \
	Source/main.m \
	Source/BrowserWindowController.m \
	Source/BrowserTab.m \
	Source/WebApp.m \
	Source/BrowserFeatures.m \
	Source/Downloads.m \
	Source/FindBar.m \
	Source/PageZoom.m \
	Source/ContextMenu.m \
	Source/Bookmarks.m \
	Source/BookmarkStar.m \
	Source/BookmarksHistoryMenus.m \
	Source/History.m \
	Source/LibraryWindow.m \
	Source/AddressSuggestions.m

# Builds against WebKit.framework (webkit-on-gnustep/webkit-framework) and the
# engine SDK it uses (webkit-on-gnustep/webkit-engine), installed in any GNUstep
# domain; see README.md. WebKit's API takes blocks, so GNUstep must use clang.
ADDITIONAL_OBJCFLAGS += -fblocks -Wall

ADDITIONAL_GUI_LIBS += -lWebKit
# History.db (BookmarksHistory.h): the base system's SQLite.
ADDITIONAL_GUI_LIBS += -lsqlite3
Browser_LIBRARIES_DEPEND_UPON += -lgnustep-gui -lgnustep-base
# gnustep-make links the blocks runtime as NextBSD names it
# (-L/usr/lib/system -lsystem_blocks; nextbsd/nextbsd#817).

# Application icon: one TIFF holding 48, 64, 128 and 256 pixel versions.
Browser_APPLICATION_ICON = Browser.tiff
Browser_RESOURCE_FILES = Resources/Browser.tiff Resources/Browser.help

include $(GNUSTEP_MAKEFILES)/application.make
