/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: MIT
 *
 * Web apps (nextbsd/nextbsd#785): File → Add to Dock… makes the current
 * site an app of its own, as Safari does on macOS.
 *
 * A web app is a bundle in ~/Applications, <Name>.app:
 *   <Name>                          a copy of Browser's executable (or, from a
 *                                   Browser built for each architecture, its
 *                                   launcher, with <cpu>-freebsd/ beside it)
 *   Resources/Info-gnustep.plist    NSExecutable, NSIcon, CFBundleName,
 *                                   CFBundleIdentifier org.nextbsd.webapp.*,
 *                                   NBWebAppURL (the site), NBWebAppBrowser
 *                                   (the Browser.app it was made from)
 *   Resources/<Name>.tiff           the site's icon
 * Because the program runs from that bundle, it is the main bundle: the
 * process, the Dock tile and the window list are the web app's, and
 * WebKit keeps its cookies under its own identifier
 * (~/Library/WebKit/org.nextbsd.webapp.*), apart from Browser's logins.
 * Browser sees NBWebAppURL and opens the site in app mode: one window, no
 * tabs, toolbar or address bar.
 */

#import <AppKit/AppKit.h>

@class WebView;

/* Is this process a web app (its main bundle has NBWebAppURL)? */
BOOL WAIsWebApp(void);
/* The web app's site and name. */
NSString *WAStartURL(void);
NSString *WAName(void);

/* A web app whose Browser has been updated copies Browser's programs
   over its own and starts again, so it never runs old code. Call first
   thing in main(). */
void WAUpdateExecutable(int argc, char **argv);

/* Browser, as it starts: make web apps left without a program for this
   computer start again (nextbsd/nextbsd#893). */
void WARepairWebApps(void);

/* File → Add to Dock…: ask for the name (and show the site's icon), make
   the web app for `view`'s page and keep it in the Dock. */
void WAAddToDock(WebView *view, NSString *title, NSWindow *parent);

/* Open `url` in Browser itself (a web app's "Open in Browser"). */
void WAOpenInBrowser(NSString *url);
