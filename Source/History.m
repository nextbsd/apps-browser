/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: MIT
 */

#import <AppKit/AppKit.h>
#import <sqlite3.h>
#import "History.h"
#import "BookmarksHistory.h"

NSString *const BHHistoryDidChangeNotification = @"BHHistoryDidChange";
NSString *const BHEntryID = @"ID";
NSString *const BHEntryURL = @"URL";
NSString *const BHEntryTitle = @"Title";
NSString *const BHEntryTime = @"Time";

#define BHMaxClosed 20

NSTimeInterval BHStartOfDay(int daysAgo)
{
    NSCalendarDate *now = [NSCalendarDate calendarDate];
    NSCalendarDate *midnight = [NSCalendarDate dateWithYear:[now yearOfCommonEra]
                                                      month:[now monthOfYear]
                                                        day:[now dayOfMonth]
                                                       hour:0 minute:0 second:0
                                                   timeZone:[now timeZone]];
    if (daysAgo)
        midnight = [midnight dateByAddingYears:0 months:0 days:-daysAgo
                                         hours:0 minutes:0 seconds:0];
    return [midnight timeIntervalSince1970];
}

static NSString *dayOf(NSTimeInterval t)
{
    return [[NSCalendarDate dateWithTimeIntervalSince1970:t]
               descriptionWithCalendarFormat:@"%Y-%m-%d"];
}

/* A LIKE pattern with `text` anywhere (or after `prefix`), \ escaping. */
static NSString *likePattern(NSString *prefix, NSString *text, BOOL anywhere)
{
    NSMutableString *m = [NSMutableString stringWithString:text];
    [m replaceOccurrencesOfString:@"\\" withString:@"\\\\" options:0 range:NSMakeRange(0, [m length])];
    [m replaceOccurrencesOfString:@"%" withString:@"\\%" options:0 range:NSMakeRange(0, [m length])];
    [m replaceOccurrencesOfString:@"_" withString:@"\\_" options:0 range:NSMakeRange(0, [m length])];
    return [NSString stringWithFormat:@"%@%@%@%%", anywhere ? @"%" : @"", prefix, m];
}

static void bindText(sqlite3_stmt *st, int i, NSString *s)
{
    if (s)
        sqlite3_bind_text(st, i, [s UTF8String], -1, SQLITE_TRANSIENT);
    else
        sqlite3_bind_null(st, i);
}

static NSString *columnText(sqlite3_stmt *st, int i)
{
    const unsigned char *t = sqlite3_column_text(st, i);
    NSString *s = t ? [NSString stringWithUTF8String:(const char *)t] : nil;
    return s ? s : @"";
}

@implementation BHHistory

+ (BHHistory *)sharedHistory
{
    static BHHistory *shared = nil;
    if (!shared)
        shared = [[BHHistory alloc] init];
    return shared;
}

- (id)init
{
    self = [super init];
    if (!self) return nil;
    _closed = [[NSMutableArray alloc] init];

    NSString *path = [BHLibraryDirectory() stringByAppendingPathComponent:@"History.db"];
    sqlite3 *db = NULL;
    if (sqlite3_open([path fileSystemRepresentation], &db) != SQLITE_OK) {
        NSLog(@"History: can't open %@: %s", path, db ? sqlite3_errmsg(db) : "no memory");
        sqlite3_close(db);
        db = NULL;
    } else {
        char *err = NULL;
        sqlite3_busy_timeout(db, 2000);
        if (sqlite3_exec(db,
                "CREATE TABLE IF NOT EXISTS visits ("
                " id INTEGER PRIMARY KEY, url TEXT NOT NULL, title TEXT,"
                " time REAL NOT NULL, day TEXT NOT NULL);"
                "CREATE INDEX IF NOT EXISTS visits_time ON visits(time);"
                "CREATE INDEX IF NOT EXISTS visits_url ON visits(url, day);",
                NULL, NULL, &err) != SQLITE_OK) {
            NSLog(@"History: %s", err ? err : "can't make the table");
            sqlite3_free(err);
        }
    }
    _db = db;
    return self;
}

- (void)dealloc
{
    sqlite3_close((sqlite3 *)_db);
    [_closed release];
    [super dealloc];
}

- (sqlite3_stmt *)_prepare:(const char *)sql
{
    sqlite3_stmt *st = NULL;
    if (!_db)
        return NULL;
    if (sqlite3_prepare_v2((sqlite3 *)_db, sql, -1, &st, NULL) != SQLITE_OK) {
        NSLog(@"History: %s", sqlite3_errmsg((sqlite3 *)_db));
        return NULL;
    }
    return st;
}

- (void)_changed
{
    [[NSNotificationCenter defaultCenter]
        postNotificationName:BHHistoryDidChangeNotification object:self];
}

- (void)recordVisitToURL:(NSString *)url
{
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    NSString *day = dayOf(now);
    sqlite3_stmt *st;

    if (!BHIsRecordableURL(url))
        return;
    /* Already visited today: move it to the top of today. */
    if (!(st = [self _prepare:"UPDATE visits SET time = ?1 WHERE url = ?2 AND day = ?3"]))
        return;
    sqlite3_bind_double(st, 1, now);
    bindText(st, 2, url);
    bindText(st, 3, day);
    sqlite3_step(st);
    sqlite3_finalize(st);
    if (sqlite3_changes((sqlite3 *)_db) == 0
        && (st = [self _prepare:"INSERT INTO visits (url, time, day) VALUES (?1, ?2, ?3)"])) {
        bindText(st, 1, url);
        sqlite3_bind_double(st, 2, now);
        bindText(st, 3, day);
        sqlite3_step(st);
        sqlite3_finalize(st);
    }
    [self _changed];
}

- (void)setTitle:(NSString *)title forURL:(NSString *)url
{
    sqlite3_stmt *st;
    title = [title stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (![title length] || !BHIsRecordableURL(url))
        return;
    if (!(st = [self _prepare:
            "UPDATE visits SET title = ?1 WHERE id = "
            "(SELECT id FROM visits WHERE url = ?2 ORDER BY time DESC LIMIT 1)"
            " AND (title IS NULL OR title <> ?1)"]))
        return;
    bindText(st, 1, title);
    bindText(st, 2, url);
    sqlite3_step(st);
    sqlite3_finalize(st);
    if (sqlite3_changes((sqlite3 *)_db) > 0)
        [self _changed];
}

- (NSArray *)_entries:(sqlite3_stmt *)st
{
    NSMutableArray *a = [NSMutableArray array];
    if (!st)
        return a;
    while (sqlite3_step(st) == SQLITE_ROW) {
        [a addObject:[NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithLongLong:sqlite3_column_int64(st, 0)], BHEntryID,
            columnText(st, 1), BHEntryURL,
            columnText(st, 2), BHEntryTitle,
            [NSNumber numberWithDouble:sqlite3_column_double(st, 3)], BHEntryTime,
            nil]];
    }
    sqlite3_finalize(st);
    return a;
}

- (NSArray *)entriesMatching:(NSString *)text limit:(int)limit
{
    sqlite3_stmt *st;
    if ([text length]) {
        st = [self _prepare:
            "SELECT id, url, title, time FROM visits"
            " WHERE url LIKE ?1 ESCAPE '\\' OR title LIKE ?1 ESCAPE '\\'"
            " ORDER BY time DESC LIMIT ?2"];
        bindText(st, 1, likePattern(@"", text, YES));
    } else {
        st = [self _prepare:"SELECT id, url, title, time FROM visits ORDER BY time DESC LIMIT ?2"];
    }
    if (st)
        sqlite3_bind_int(st, 2, limit);
    return [self _entries:st];
}

- (NSArray *)todaysEntries:(int)limit
{
    sqlite3_stmt *st = [self _prepare:
        "SELECT id, url, title, time FROM visits WHERE time >= ?1 ORDER BY time DESC LIMIT ?2"];
    if (st) {
        sqlite3_bind_double(st, 1, BHStartOfDay(0));
        sqlite3_bind_int(st, 2, limit);
    }
    return [self _entries:st];
}

- (NSArray *)suggestionsFor:(NSString *)text limit:(int)limit
{
    sqlite3_stmt *st;
    if (![text length])
        return [NSArray array];
    st = [self _prepare:
        "SELECT MAX(id), url,"
        " (SELECT v.title FROM visits v WHERE v.url = visits.url AND v.title IS NOT NULL"
        "  ORDER BY v.time DESC LIMIT 1),"
        " MAX(time) AS t FROM visits"
        " WHERE url LIKE ?1 ESCAPE '\\' OR title LIKE ?1 ESCAPE '\\'"
        " GROUP BY url"
        " ORDER BY (url LIKE ?2 ESCAPE '\\' OR url LIKE ?3 ESCAPE '\\') DESC,"
        "  COUNT(*) DESC, t DESC LIMIT ?4"];
    if (st) {
        bindText(st, 1, likePattern(@"", text, YES));
        bindText(st, 2, likePattern(@"://", text, YES));
        bindText(st, 3, likePattern(@"://www.", text, YES));
        sqlite3_bind_int(st, 4, limit);
    }
    return [self _entries:st];
}

- (void)removeEntriesWithIDs:(NSArray *)ids
{
    sqlite3_stmt *st = [self _prepare:"DELETE FROM visits WHERE id = ?1"];
    if (!st)
        return;
    sqlite3_exec((sqlite3 *)_db, "BEGIN", NULL, NULL, NULL);
    for (NSNumber *n in ids) {
        sqlite3_bind_int64(st, 1, [n longLongValue]);
        sqlite3_step(st);
        sqlite3_reset(st);
    }
    sqlite3_exec((sqlite3 *)_db, "COMMIT", NULL, NULL, NULL);
    sqlite3_finalize(st);
    [self _changed];
}

- (void)clearSince:(NSTimeInterval)time
{
    sqlite3_stmt *st = [self _prepare:"DELETE FROM visits WHERE time >= ?1"];
    if (st) {
        sqlite3_bind_double(st, 1, time);
        sqlite3_step(st);
        sqlite3_finalize(st);
    }
    if (time <= 0)
        sqlite3_exec((sqlite3 *)_db, "VACUUM", NULL, NULL, NULL);
    [_closed removeAllObjects];
    [self _changed];
}

- (void)noteClosedURL:(NSString *)url title:(NSString *)title
{
    if (!BHIsRecordableURL(url))
        return;
    /* The tab's own placeholders say nothing about the page. */
    if ([[NSArray arrayWithObjects:@"Untitled", @"New Tab", @"Failed to load", nil] containsObject:title])
        title = BHShortURL(url);
    [_closed addObject:[NSDictionary dictionaryWithObjectsAndKeys:
        url, BHEntryURL, [title length] ? title : url, BHEntryTitle, nil]];
    while ([_closed count] > BHMaxClosed)
        [_closed removeObjectAtIndex:0];
    [self _changed];
}

- (NSArray *)recentlyClosed
{
    return [[_closed reverseObjectEnumerator] allObjects];
}

- (NSDictionary *)takeRecentlyClosedAtIndex:(NSUInteger)i
{
    NSUInteger n = [_closed count];
    NSDictionary *d;
    if (i >= n)
        return nil;
    d = [[[_closed objectAtIndex:n - 1 - i] retain] autorelease];
    [_closed removeObjectAtIndex:n - 1 - i];
    [self _changed];
    return d;
}

@end

/* ---- Clear History… ---- */

#define CHWidth 400.0
#define CHMargin 24.0
#define CHBottom 20.0
#define CHButtonW 110.0
#define CHButtonH 20.0
#define CHGap 12.0

void BHRunClearHistoryPanel(NSWindow *parent)
{
    CGFloat h = CHMargin + 22 + 8 + 26 + 8 + 32 + 20 + CHButtonH + CHBottom;
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, CHWidth, h)
                                                styleMask:NSTitledWindowMask
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
    NSView *cv = [panel contentView];
    CGFloat y = h - CHMargin - 22;
    NSTextField *label = [[[NSTextField alloc] initWithFrame:
        NSMakeRect(CHMargin, y, CHWidth - 2 * CHMargin, 22)] autorelease];
    NSPopUpButton *range;
    NSTextField *note;
    NSButton *clear, *cancel;
    NSInteger answer;

    y -= 8 + 26;
    range = [[[NSPopUpButton alloc] initWithFrame:
        NSMakeRect(CHMargin, y, 220, 26) pullsDown:NO] autorelease];
    y -= 8 + 32;
    note = [[[NSTextField alloc] initWithFrame:
        NSMakeRect(CHMargin, y, CHWidth - 2 * CHMargin, 32)] autorelease];
    clear = [[[NSButton alloc] initWithFrame:
        NSMakeRect(CHWidth - CHMargin - CHButtonW, CHBottom, CHButtonW, CHButtonH)] autorelease];
    cancel = [[[NSButton alloc] initWithFrame:
        NSMakeRect(CHWidth - CHMargin - 2 * CHButtonW - CHGap, CHBottom, CHButtonW, CHButtonH)] autorelease];

    [panel setTitle:@"Clear History"];
    for (NSTextField *t in [NSArray arrayWithObjects:label, note, nil]) {
        [t setEditable:NO]; [t setBordered:NO]; [t setBezeled:NO];
        [t setDrawsBackground:NO]; [t setSelectable:NO];
    }
    [label setStringValue:@"Clear the pages you visited in:"];
    [range addItemsWithTitles:[NSArray arrayWithObjects:@"the last hour", @"today",
                                  @"today and yesterday", @"all history", nil]];
    [range selectItemAtIndex:1];
    [note setStringValue:@"Recently Closed is cleared too. Bookmarks are kept."];
    [note setFont:[NSFont systemFontOfSize:11.0]];
    [clear setTitle:@"Clear History"];
    [clear setKeyEquivalent:@"\r"];
    [clear setTarget:NSApp]; [clear setAction:@selector(stopModal)];
    [cancel setTitle:@"Cancel"];
    [cancel setKeyEquivalent:@"\033"];
    [cancel setTarget:NSApp]; [cancel setAction:@selector(abortModal)];
    [cv addSubview:label]; [cv addSubview:range]; [cv addSubview:note];
    [cv addSubview:clear]; [cv addSubview:cancel];
    if (parent) {
        NSRect pf = [parent frame], f = [panel frame];
        [panel setFrameOrigin:NSMakePoint(NSMidX(pf) - NSWidth(f) / 2,
                                          NSMaxY(pf) - NSHeight(f) - 60)];
    } else {
        [panel center];
    }

    answer = [NSApp runModalForWindow:panel];
    if (answer == NSModalResponseStop || answer == NSModalResponseOK) {
        NSTimeInterval since = 0;
        switch ([range indexOfSelectedItem]) {
        case 0: since = [[NSDate date] timeIntervalSince1970] - 3600; break;
        case 1: since = BHStartOfDay(0); break;
        case 2: since = BHStartOfDay(1); break;
        default: since = 0; break;
        }
        [[BHHistory sharedHistory] clearSince:since];
    }
    [panel orderOut:nil];
    [panel release];
}
