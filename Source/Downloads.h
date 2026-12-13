/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: MIT
 */

/* Downloads (nextbsd/nextbsd#914): the list of files Browser has
 * downloaded, the Downloads window (Window › Downloads, ⌥⌘L) and the
 * toolbar button with its progress ring. The list is kept in
 * ~/Library/Browser/Downloads.plist, so it survives quitting. */
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

/* Posted whenever a download starts, moves on, ends or is removed. */
extern NSString *const BrowserDownloadsDidChangeNotification;

@interface DownloadManager : NSObject
{
    NSMutableArray *_items;      /* DownloadItem, newest first */
    NSPanel        *_panel;
    NSView         *_listView;
    NSTextField    *_countField;
    NSButton       *_clearButton;
    NSDate         *_lastRefresh;
}

+ (DownloadManager *)sharedManager;

/* From each tab's WebDownloadDelegate. */
- (void)webDownloadDidBegin:(WebDownload *)d;
- (void)webDownloadDidChangeProgress:(WebDownload *)d;
- (void)webDownloadDidFinish:(WebDownload *)d;
- (void)webDownload:(WebDownload *)d didFailWithError:(NSError *)e;
/* Stop was clicked for it. */
- (BOOL)isStopping:(WebDownload *)d;

/* Download Linked File and Save Image… (ContextMenu.m): Browser fetches
 * the file itself. A nil path saves it in the Downloads folder. */
- (void)downloadURL:(NSString *)url toPath:(NSString *)path;

/* Window › Downloads, and the toolbar button. */
- (void)showDownloads:(id)sender;

/* For the toolbar button: how far the running downloads have got together
 * (0..1), or -1 when nothing is downloading. */
- (double)overallProgress;
@end

/* The toolbar button: an arrow, with a ring that fills as files arrive. */
@interface DownloadsButton : NSButton
@end
