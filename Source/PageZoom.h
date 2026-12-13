/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: MIT
 */

/* Page zoom (nextbsd/nextbsd#918): View › Zoom In, Zoom Out, Actual Size.
 * The whole page scales and reflows, through CSS zoom on its root element.
 * Each site's zoom is remembered (the PageZoom default) and set again after
 * every load. Pages that measure themselves with scripts can place a few
 * things slightly off while zoomed; WebKit's own page zoom will fix that. */
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

#import "BrowserWindowController.h"

@interface BrowserWindowController (Zoom)
- (void)browserZoomIn:(id)sender;
- (void)browserZoomOut:(id)sender;
- (void)browserActualSize:(id)sender;
@end

/* Set the page's zoom from its site's setting (after a commit and a load). */
void PZApplyZoom(WebView *w);
