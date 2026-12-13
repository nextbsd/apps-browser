/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: MIT
 *
 * History (nextbsd/nextbsd#917): the pages visited, in
 * ~/Library/Browser/History.db (SQLite), and the tabs closed since
 * Browser started (Recently Closed).
 *
 * A page visited again on the same day moves to the top of that day
 * rather than being listed twice.
 */

#import <Foundation/Foundation.h>

/* Posted when history or Recently Closed changes. */
extern NSString *const BHHistoryDidChangeNotification;

/* Keys of an entry. */
extern NSString *const BHEntryID;      /* NSNumber */
extern NSString *const BHEntryURL;
extern NSString *const BHEntryTitle;   /* may be empty */
extern NSString *const BHEntryTime;    /* NSNumber, seconds since 1970 */

@interface BHHistory : NSObject
{
    void           *_db;      /* sqlite3 * */
    NSMutableArray *_closed;  /* {URL, Title}, newest last */
}

+ (BHHistory *)sharedHistory;

- (void)recordVisitToURL:(NSString *)url;
- (void)setTitle:(NSString *)title forURL:(NSString *)url;

/* Newest first. Text, when given, matches titles and addresses. */
- (NSArray *)entriesMatching:(NSString *)text limit:(int)limit;
/* Today's pages, newest first. */
- (NSArray *)todaysEntries:(int)limit;
/* For the address field: pages whose address or title has `text`,
   those starting with it first, then the most visited. */
- (NSArray *)suggestionsFor:(NSString *)text limit:(int)limit;

- (void)removeEntriesWithIDs:(NSArray *)ids;
/* Everything visited since `time` (seconds since 1970; 0: everything),
   and Recently Closed with it. */
- (void)clearSince:(NSTimeInterval)time;

/* Recently Closed: {URL, Title}, newest first. */
- (void)noteClosedURL:(NSString *)url title:(NSString *)title;
- (NSArray *)recentlyClosed;
- (NSDictionary *)takeRecentlyClosedAtIndex:(NSUInteger)i;
@end

/* Midnight starting today, and `days` days before it, local time. */
NSTimeInterval BHStartOfDay(int daysAgo);
