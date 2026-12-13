/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: MIT
 *
 * The address field's suggestions (nextbsd/nextbsd#917): as you type, a
 * list under the field of bookmarks and pages from history whose title or
 * address has what you typed. Click one to go there; or ↓ and ↑ to pick
 * one, Return to go, Esc to close the list.
 */

#import <AppKit/AppKit.h>

@class BrowserWindowController;
@class BHSuggestionsView;

@interface BHSuggestions : NSObject
{
    NSTextField             *_field;        /* unretained: the window's */
    BrowserWindowController *_controller;   /* unretained */
    NSPanel                 *_panel;
    BHSuggestionsView       *_view;
    NSArray                 *_items;        /* {URL, Title} */
    NSInteger                _selected;
}
- (id)initWithField:(NSTextField *)field controller:(BrowserWindowController *)c;
- (void)hide;
- (void)choose:(NSInteger)row;   /* go to that suggestion */
@end
