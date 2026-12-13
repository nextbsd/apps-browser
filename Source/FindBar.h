/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: MIT
 */

/* Find in page (nextbsd/nextbsd#915): a bar at the top of the page, under
 * the tabs. A script run in the page finds the visible text, matches that
 * run across tags included, highlights every match with the CSS Custom
 * Highlight API (the page's HTML is not changed), the current one in a
 * colour of its own, and scrolls to it. Limits accepted for 27.0: frames
 * from other sites, text typed in form fields and closed shadow DOM aren't
 * searched. */
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

#import "BrowserWindowController.h"
@class BrowserTab;

@interface FindBar : NSView
{
    BrowserWindowController *_controller;   /* unretained: owns the window */
    NSTextField *_field;
    NSButton    *_prev, *_next, *_matchCase, *_done;
    NSTextField *_status;
    WebView     *_searched;                 /* the page last searched */
}
@end

/* Edit › Find. */
@interface BrowserWindowController (Find)
- (void)browserFind:(id)sender;
- (void)browserFindNext:(id)sender;
- (void)browserFindPrevious:(id)sender;
- (void)browserUseSelectionForFind:(id)sender;
@end

/* The hooks (BrowserFeatures.h). */
void FBTabDidSwitch(BrowserWindowController *c);
void FBPageDidCommit(BrowserTab *tab, BrowserWindowController *c);
void FBPageDidFinish(BrowserTab *tab, BrowserWindowController *c);
