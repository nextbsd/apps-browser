/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: MIT
 *
 * What Bookmarks and History add to each browser window: the star button
 * at the end of the address field, the bookmarks bar under it
 * (View › Show Bookmarks Bar) and the address field's suggestions.
 */

#import <AppKit/AppKit.h>
#import "BookmarksHistory.h"
#import "Bookmarks.h"
#import "AddressSuggestions.h"
#import "BrowserWindowController.h"

#define BBHeight 24.0
#define BBMaxTitle 24
#define BBStarWidth 28.0

static NSString *const BHShowBarKey = @"ShowBookmarksBar";

/* ---- The bar ---- */

@interface BHBookmarksBarView : NSView
{
    BrowserWindowController *_controller;   /* unretained */
    NSArray *_items;
    CGFloat  _builtWidth;
}
- (id)initWithFrame:(NSRect)f controller:(BrowserWindowController *)c;
- (void)rebuild;
@end

@implementation BHBookmarksBarView

- (id)initWithFrame:(NSRect)f controller:(BrowserWindowController *)c
{
    self = [super initWithFrame:f];
    if (!self) return nil;
    _controller = c;
    [self setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(rebuild)
                                                 name:BHBookmarksDidChangeNotification object:nil];
    [self rebuild];
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_items release];
    [super dealloc];
}

static NSString *shortTitle(NSString *t)
{
    if ([t length] > BBMaxTitle)
        t = [[t substringToIndex:BBMaxTitle - 1] stringByAppendingString:@"…"];
    return t;
}

- (NSButton *)_button:(NSString *)title x:(CGFloat)x tag:(NSInteger)tag
{
    NSFont *font = [NSFont systemFontOfSize:12.0];
    CGFloat w = [font widthOfString:title] + 16.0;
    NSButton *b = [[[NSButton alloc] initWithFrame:NSMakeRect(x, 2, w, BBHeight - 4)] autorelease];
    [b setTitle:title];
    [b setFont:font];
    [b setBordered:NO];
    [b setTag:tag];
    [b setTarget:self];
    [b setAction:@selector(itemClicked:)];
    return b;
}

- (void)rebuild
{
    NSArray *items = [[[BHBookmarks sharedBookmarks] bar] objectForKey:BHChildren];
    CGFloat x = 6.0, limit = NSWidth([self bounds]) - 30.0;
    NSUInteger i, n = [items count];

    [_items release];
    _items = [items copy];
    _builtWidth = NSWidth([self bounds]);
    while ([[self subviews] count])
        [[[self subviews] lastObject] removeFromSuperview];

    if (n == 0) {
        NSTextField *t = [[[NSTextField alloc] initWithFrame:
            NSMakeRect(10, 3, 500, BBHeight - 6)] autorelease];
        [t setEditable:NO]; [t setSelectable:NO]; [t setBordered:NO];
        [t setBezeled:NO]; [t setDrawsBackground:NO];
        [t setFont:[NSFont systemFontOfSize:11.0]];
        [t setTextColor:[NSColor disabledControlTextColor]];
        [t setStringValue:@"Bookmarks you add to the Bookmarks Bar appear here."];
        [self addSubview:t];
        return;
    }
    for (i = 0; i < n; i++) {
        NSDictionary *item = [_items objectAtIndex:i];
        NSString *title = shortTitle([item objectForKey:BHTitle]);
        NSButton *b;
        if (BHIsFolder(item))
            title = [title stringByAppendingString:@" ▾"];
        b = [self _button:title x:x tag:(NSInteger)i];
        if (NSMaxX([b frame]) > limit) {
            /* The rest go in a menu at the end. */
            NSButton *more = [self _button:@"»" x:NSWidth([self bounds]) - 28.0 tag:-1 - (NSInteger)i];
            [more setAutoresizingMask:NSViewMinXMargin];
            [self addSubview:more];
            break;
        }
        if (!BHIsFolder(item))
            [b setToolTip:[item objectForKey:BHURL]];
        [self addSubview:b];
        x = NSMaxX([b frame]) + 2.0;
    }
}

- (void)resizeWithOldSuperviewSize:(NSSize)old
{
    [super resizeWithOldSuperviewSize:old];
    if (NSWidth([self bounds]) != _builtWidth)
        [self rebuild];
}

- (void)itemClicked:(id)sender
{
    NSInteger tag = [sender tag];
    NSMenu *menu = nil;
    NSDictionary *item;

    if (tag < 0) {
        /* » : the bookmarks that didn't fit. */
        NSMutableDictionary *rest = [NSMutableDictionary dictionary];
        NSUInteger from = (NSUInteger)(-1 - tag);
        [rest setObject:[_items subarrayWithRange:NSMakeRange(from, [_items count] - from)]
                 forKey:BHChildren];
        menu = BHMenuForFolder(rest, @"Bookmarks Bar");
    } else if ((NSUInteger)tag < [_items count]) {
        item = [_items objectAtIndex:(NSUInteger)tag];
        if (BHIsFolder(item))
            menu = BHMenuForFolder(item, [item objectForKey:BHTitle]);
        else
            [_controller loadURLString:[item objectForKey:BHURL]];
    }
    if (menu && [menu numberOfItems])
        [NSMenu popUpContextMenu:menu withEvent:[NSApp currentEvent] forView:sender];
}

@end

/* ---- Each window's parts ---- */

@interface BHWindowParts : NSObject
{
@public
    BrowserWindowController *controller;   /* unretained */
    NSWindow           *window;            /* unretained */
    NSView             *bar;
    NSTextField        *urlField;
    NSTabView          *tabView;
    NSButton           *star;
    BHBookmarksBarView *bookmarksBar;
    BOOL                barShown;
    BHSuggestions      *suggestions;
    NSString           *url, *title;
}
- (void)setBarShown:(BOOL)shown;
- (void)updateStar;
@end

static NSMutableArray *sParts;

static BHWindowParts *partsFor(BrowserWindowController *c)
{
    for (BHWindowParts *p in sParts)
        if (p->controller == c)
            return p;
    return nil;
}

@implementation BHWindowParts

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [bookmarksBar release];
    [suggestions release];
    [url release];
    [title release];
    [super dealloc];
}

- (void)setBarShown:(BOOL)shown
{
    NSRect tf;
    if (shown == barShown)
        return;
    barShown = shown;
    tf = [tabView frame];
    if (shown) {
        NSRect bf = [bar frame];
        [bookmarksBar setFrame:NSMakeRect(0, NSMinY(bf) - BBHeight, NSWidth(bf), BBHeight)];
        [bookmarksBar rebuild];
        [[bar superview] addSubview:bookmarksBar];
        tf.size.height -= BBHeight;
    } else {
        [bookmarksBar removeFromSuperview];
        tf.size.height += BBHeight;
    }
    [tabView setFrame:tf];
    [[bar superview] setNeedsDisplay:YES];
}

- (void)updateStar
{
    BOOL marked = [[BHBookmarks sharedBookmarks] hasBookmarkForURL:url];
    [star setTitle:marked ? @"★" : @"☆"];
    [star setToolTip:marked ? @"This page is in your bookmarks. Add it again"
                            : @"Add this page to your bookmarks"];
}

- (void)addBookmark:(id)sender
{
    (void)sender;
    BHAddBookmarkTitled(title, url, window);
}

- (void)windowWillClose:(NSNotification *)n
{
    (void)n;
    [suggestions hide];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [sParts removeObjectIdenticalTo:self];
}

@end

void BHInstallInWindow(BrowserWindowController *c, NSView *bar,
                       NSTextField *urlField, NSTabView *tabView)
{
    BHWindowParts *p = [[BHWindowParts new] autorelease];
    NSRect f = [urlField frame];

    if (!sParts)
        sParts = [[NSMutableArray alloc] init];
    [[NSUserDefaults standardUserDefaults] registerDefaults:
        [NSDictionary dictionaryWithObject:@"YES" forKey:BHShowBarKey]];

    p->controller = c;
    p->window = [c window];
    p->bar = bar;
    p->urlField = urlField;
    p->tabView = tabView;

    /* ☆ at the end of the address field. */
    f.size.width -= BBStarWidth + 4.0;
    [urlField setFrame:f];
    p->star = [[[NSButton alloc] initWithFrame:
        NSMakeRect(NSMaxX(f) + 3.0, NSMinY(f), BBStarWidth, NSHeight(f))] autorelease];
    [p->star setBezelStyle:NSRegularSquareBezelStyle];
    [p->star setFont:[NSFont systemFontOfSize:15.0]];
    [p->star setAutoresizingMask:NSViewMinXMargin];
    [p->star setTarget:p];
    [p->star setAction:@selector(addBookmark:)];
    [bar addSubview:p->star];
    [p updateStar];

    p->bookmarksBar = [[BHBookmarksBarView alloc] initWithFrame:
        NSMakeRect(0, 0, NSWidth([bar frame]), BBHeight) controller:c];
    [p setBarShown:[[NSUserDefaults standardUserDefaults] boolForKey:BHShowBarKey]];

    p->suggestions = [[BHSuggestions alloc] initWithField:urlField controller:c];

    [[NSNotificationCenter defaultCenter] addObserver:p selector:@selector(updateStar)
                                                 name:BHBookmarksDidChangeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:p selector:@selector(windowWillClose:)
                                                 name:NSWindowWillCloseNotification object:p->window];
    [sParts addObject:p];
}

void BHWindowDidChangeState(BrowserWindowController *c, NSString *url, NSString *title)
{
    BHWindowParts *p = partsFor(c);
    if (!p)
        return;
    if (url != p->url) {
        [p->url release];
        p->url = [url copy];
    }
    if (title != p->title) {
        [p->title release];
        p->title = [title copy];
    }
    [p updateStar];
}

/* The front window's page, for Bookmarks › Add Bookmark…. */
void BHAddBookmarkForFrontWindow(void)
{
    BHWindowParts *p = partsFor(BHFrontController());
    if (!p) {
        NSBeep();
        return;
    }
    BHAddBookmarkTitled(p->title, p->url, p->window);
}

BOOL BHBookmarksBarShown(void)
{
    return [[NSUserDefaults standardUserDefaults] boolForKey:BHShowBarKey];
}

void BHSetBookmarksBarShown(BOOL shown)
{
    [[NSUserDefaults standardUserDefaults] setBool:shown forKey:BHShowBarKey];
    for (BHWindowParts *p in sParts)
        [p setBarShown:shown];
}
