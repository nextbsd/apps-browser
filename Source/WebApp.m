/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: MIT
 */

#import "WebApp.h"
#import <WebKit/WebKit.h>

#include <sys/stat.h>
#include <errno.h>
#include <string.h>
#include <unistd.h>

static NSString *const WADockKeepNotification = @"org.nextbsd.Dock.KeepApplications";

static NSDictionary *WAInfo(void)
{
    return [[NSBundle mainBundle] infoDictionary];
}

BOOL WAIsWebApp(void)
{
    return [[WAInfo() objectForKey:@"NBWebAppURL"] length] > 0;
}

NSString *WAStartURL(void)
{
    return [WAInfo() objectForKey:@"NBWebAppURL"];
}

NSString *WAName(void)
{
    NSString *n = [WAInfo() objectForKey:@"CFBundleName"];
    return [n length] ? n : [[NSProcessInfo processInfo] processName];
}

/* The Browser.app a web app came from, or the usual places. */
static NSString *WABrowserExecutable(void)
{
    NSMutableArray *candidates = [NSMutableArray array];
    NSString *from = [WAInfo() objectForKey:@"NBWebAppBrowser"];
    NSFileManager *fm = [NSFileManager defaultManager];

    if ([from length])
        [candidates addObject:from];
    [candidates addObject:[NSHomeDirectory() stringByAppendingPathComponent:
                              @"Applications/Browser.app"]];
    [candidates addObject:@"/Local/Applications/Browser.app"];
    [candidates addObject:@"/System/Applications/Browser.app"];
    for (NSString *b in candidates) {
        NSString *exe = [b stringByAppendingPathComponent:@"Browser"];
        if ([fm isExecutableFileAtPath:exe])
            return exe;
    }
    return nil;
}

void WAUpdateExecutable(int argc, char **argv)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *me, *browser, *next;

    (void)argc;
    if (!WAIsWebApp()) { [pool release]; return; }
    me = [[NSBundle mainBundle] executablePath];
    browser = WABrowserExecutable();
    if (![me length] || ![browser length]
        || [fm contentsEqualAtPath:me andPath:browser]) {
        [pool release];
        return;
    }
    /* Copy beside, then rename over: a running executable can be replaced
       by rename, not written. */
    next = [me stringByAppendingString:@".new"];
    [fm removeFileAtPath:next handler:nil];
    if ([fm copyPath:browser toPath:next handler:nil]
        && chmod([next fileSystemRepresentation], 0755) == 0
        && rename([next fileSystemRepresentation], [me fileSystemRepresentation]) == 0) {
        NSLog(@"%@: updated from %@", WAName(), browser);
        execv([me fileSystemRepresentation], argv);
        NSLog(@"%@: can't start again: %s", WAName(), strerror(errno));
    }
    [pool release];
}

void WAOpenInBrowser(NSString *url)
{
    NSString *exe = WABrowserExecutable();

    if (![url length] || !exe)
        return;
    [NSTask launchedTaskWithLaunchPath:exe arguments:[NSArray arrayWithObject:url]];
}

/* ---- Add to Dock ---- */

/* The site's best icon: the largest apple-touch-icon or sized icon link,
   else /favicon.ico. */
static NSString *const WAIconScript =
    @"(function(){var b=null,bs=-1;"
    @"var ls=document.querySelectorAll('link[rel~=\"icon\"],link[rel~=\"apple-touch-icon\"],"
    @"link[rel~=\"apple-touch-icon-precomposed\"]');"
    @"for(var i=0;i<ls.length;i++){var l=ls[i],s=0;"
    @"var m=(l.getAttribute('sizes')||'').match(/(\\d+)x/);if(m)s=+m[1];"
    @"if(/apple-touch/.test(l.rel)&&!s)s=180;if(s>bs){bs=s;b=l.href;}}"
    @"return b||(location.origin+'/favicon.ico');})()";

static NSImage *WAFetchIcon(NSString *url)
{
    NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:
                        [NSString stringWithFormat:@"webapp-icon-%d", getpid()]];
    NSTask *fetch;
    NSImage *img = nil;

    if (![url hasPrefix:@"http"])
        return nil;
    fetch = [[NSTask alloc] init];
    [fetch setLaunchPath:@"/usr/bin/fetch"];
    [fetch setArguments:[NSArray arrayWithObjects:@"-q", @"-T", @"10", @"-o", tmp, url, nil]];
    NS_DURING
        [fetch launch];
        [fetch waitUntilExit];
        /* From the bytes: the file has no extension, and NSImage picks
           its reader by extension when given a path. */
        if ([fetch terminationStatus] == 0)
            img = [[[NSImage alloc] initWithData:
                       [NSData dataWithContentsOfFile:tmp]] autorelease];
    NS_HANDLER
        img = nil;
    NS_ENDHANDLER
    [fetch release];
    [[NSFileManager defaultManager] removeFileAtPath:tmp handler:nil];
    if (img && ([[img representations] count] == 0 || [img size].width < 1))
        img = nil;
    return img;
}

/* "Jitsi Meet - Secure video conferencing" → "Jitsi Meet". */
static NSString *WADefaultName(NSString *title, NSString *url)
{
    NSArray *seps = [NSArray arrayWithObjects:@" - ", @" | ", @" — ", @" · ", @": ", nil];
    NSString *name = title;

    for (NSString *s in seps) {
        NSRange r = [name rangeOfString:s];
        if (r.location != NSNotFound && r.location > 0)
            name = [name substringToIndex:r.location];
    }
    name = [name stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (![name length])
        name = [[NSURL URLWithString:url] host];
    return [name length] ? name : @"Web App";
}

/* Every kind of space (Apple's titles have non-breaking ones) as " ". */
static NSString *WAPlainSpaces(NSString *name)
{
    NSMutableString *s = [NSMutableString string];
    NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];

    for (NSUInteger i = 0; i < [name length]; i++) {
        unichar c = [name characterAtIndex:i];
        if ([ws characterIsMember:c] || c == 0x00a0 || c == 0x202f || c == 0x2007)
            [s appendString:@" "];
        else if (c >= 0xe000 && c <= 0xf8ff)
            ;   /* private use: Apple's logo in "\uf8ff Music", unreadable */
        else if ((c >= 0x200b && c <= 0x200f) || (c >= 0x202a && c <= 0x202e)
                 || (c >= 0x2060 && c <= 0x206f) || c == 0xfeff)
            ;   /* invisible marks: Apple Music's title starts with U+200E */
        else
            [s appendFormat:@"%C", c];
    }
    return [s stringByTrimmingCharactersInSet:ws];
}

/* A file name: plain ASCII (the session's C strings may be ASCII, and
   paths go through them), no slashes, no leading dot. The name people
   see, CFBundleName, keeps every character. */
static NSString *WASafeName(NSString *name)
{
    /* "é" → "e": take the base letter, then keep plain ASCII only */
    NSString *plain = [WAPlainSpaces(name) decomposedStringWithCanonicalMapping];
    NSMutableString *s = [NSMutableString string];

    for (NSUInteger i = 0; i < [plain length]; i++) {
        unichar c = [plain characterAtIndex:i];
        if (c >= 0x20 && c < 0x7f)
            [s appendFormat:@"%C", c];
    }
    [s setString:[s stringByTrimmingCharactersInSet:
                     [NSCharacterSet whitespaceCharacterSet]]];

    [s replaceOccurrencesOfString:@"/" withString:@"-" options:0
                            range:NSMakeRange(0, [s length])];
    while ([s hasPrefix:@"."])
        [s deleteCharactersInRange:NSMakeRange(0, 1)];
    return [s length] ? s : @"Web App";
}

/* "Jitsi Meet" → "jitsi-meet", for the bundle identifier. */
static NSString *WASlug(NSString *name)
{
    NSMutableString *s = [NSMutableString string];
    NSString *lower = [name lowercaseString];
    BOOL dash = NO;

    for (NSUInteger i = 0; i < [lower length]; i++) {
        unichar c = [lower characterAtIndex:i];
        if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) {
            [s appendFormat:@"%C", c];
            dash = NO;
        } else if (!dash && [s length]) {
            [s appendString:@"-"];
            dash = YES;
        }
    }
    while ([s hasSuffix:@"-"])
        [s deleteCharactersInRange:NSMakeRange([s length] - 1, 1)];
    return [s length] ? s : @"webapp";
}

/* Make <Name>.app in ~/Applications; its path, or nil and *why. */
static NSString *WAMakeBundle(NSString *name, NSString *url, NSImage *icon, NSString **why)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *apps = [[NSSearchPathForDirectoriesInDomains(NSApplicationDirectory,
                          NSUserDomainMask, YES) lastObject] copy];
    NSString *base = WASafeName(name), *path, *exe, *res;
    NSMutableDictionary *info;
    NSData *tiff;
    int n = 1;

    [apps autorelease];
    if (![apps length])
        apps = [NSHomeDirectory() stringByAppendingPathComponent:@"Applications"];
    [fm createDirectoryAtPath:apps withIntermediateDirectories:YES attributes:nil error:NULL];
    path = [apps stringByAppendingPathComponent:[base stringByAppendingPathExtension:@"app"]];
    while ([fm fileExistsAtPath:path]) {
        n++;
        path = [apps stringByAppendingPathComponent:
                   [[NSString stringWithFormat:@"%@ %d", base, n] stringByAppendingPathExtension:@"app"]];
    }
    if (n > 1) {
        name = [NSString stringWithFormat:@"%@ %d", name, n];
        base = [NSString stringWithFormat:@"%@ %d", base, n];
    }
    res = [path stringByAppendingPathComponent:@"Resources"];
    if (![fm createDirectoryAtPath:res withIntermediateDirectories:YES attributes:nil error:NULL]) {
        *why = [NSString stringWithFormat:@"Can't create %@.", path];
        return nil;
    }
    exe = [path stringByAppendingPathComponent:base];
    if (![fm copyPath:[[NSBundle mainBundle] executablePath] toPath:exe handler:nil]
        || chmod([exe fileSystemRepresentation], 0755) != 0) {
        *why = @"Can't copy Browser into the new app.";
        return nil;
    }
    info = [NSMutableDictionary dictionary];
    [info setObject:base forKey:@"NSExecutable"];
    [info setObject:@"NSApplication" forKey:@"NSPrincipalClass"];
    [info setObject:name forKey:@"CFBundleName"];
    [info setObject:[@"org.nextbsd.webapp." stringByAppendingString:
                        [NSString stringWithFormat:@"%@-%08x", WASlug(name),
                            (unsigned)[path hash]]]
             forKey:@"CFBundleIdentifier"];
    [info setObject:url forKey:@"NBWebAppURL"];
    [info setObject:[[NSBundle mainBundle] bundlePath] forKey:@"NBWebAppBrowser"];
    if (icon && (tiff = [icon TIFFRepresentation])) {
        NSString *iconName = [base stringByAppendingPathExtension:@"tiff"];
        if ([tiff writeToFile:[res stringByAppendingPathComponent:iconName] atomically:YES])
            [info setObject:iconName forKey:@"NSIcon"];
    }
    if (![info writeToFile:[res stringByAppendingPathComponent:@"Info-gnustep.plist"]
                atomically:YES]) {
        *why = @"Can't write the new app's Info-gnustep.plist.";
        return nil;
    }
    return path;
}

/* The Add to Dock panel: the icon, the name, Cancel and Add. Returns the
   name, or nil if cancelled. */
static NSString *WAAskName(NSString *name, NSImage *icon, NSString *url)
{
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 420, 150)
                                                styleMask:NSTitledWindowMask
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
    NSView *cv = [panel contentView];
    NSImageView *iv = [[[NSImageView alloc] initWithFrame:NSMakeRect(20, 62, 64, 64)] autorelease];
    NSTextField *label = [[[NSTextField alloc] initWithFrame:NSMakeRect(100, 104, 300, 22)] autorelease];
    NSTextField *site = [[[NSTextField alloc] initWithFrame:NSMakeRect(100, 84, 300, 18)] autorelease];
    NSTextField *field = [[[NSTextField alloc] initWithFrame:NSMakeRect(100, 56, 300, 24)] autorelease];
    NSButton *add = [[[NSButton alloc] initWithFrame:NSMakeRect(310, 12, 90, 28)] autorelease];
    NSButton *cancel = [[[NSButton alloc] initWithFrame:NSMakeRect(212, 12, 90, 28)] autorelease];
    NSInteger answer;
    NSString *result = nil;

    [panel setTitle:@"Add to Dock"];
    [iv setImage:icon];
    [iv setImageScaling:NSImageScaleProportionallyUpOrDown];
    for (NSTextField *t in [NSArray arrayWithObjects:label, site, nil]) {
        [t setEditable:NO]; [t setBordered:NO]; [t setBezeled:NO];
        [t setDrawsBackground:NO]; [t setSelectable:NO];
    }
    [label setStringValue:@"Add this website to the Dock as an app:"];
    [site setStringValue:[[NSURL URLWithString:url] host] ?: url];
    [site setFont:[NSFont systemFontOfSize:10.0]];
    [field setStringValue:name];
    [add setTitle:@"Add"];
    [add setKeyEquivalent:@"\r"];
    [add setTarget:NSApp]; [add setAction:@selector(stopModal)];
    [add setTag:NSModalResponseOK];
    [cancel setTitle:@"Cancel"];
    [cancel setKeyEquivalent:@"\033"];
    [cancel setTarget:NSApp]; [cancel setAction:@selector(abortModal)];
    [cv addSubview:iv]; [cv addSubview:label]; [cv addSubview:site];
    [cv addSubview:field]; [cv addSubview:add]; [cv addSubview:cancel];
    [panel center];
    [panel makeFirstResponder:field];
    answer = [NSApp runModalForWindow:panel];
    if (answer == NSModalResponseStop || answer == NSModalResponseOK) {
        result = [[field stringValue] stringByTrimmingCharactersInSet:
                     [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (![result length])
            result = nil;
    }
    [panel orderOut:nil];
    [panel release];
    return result;
}

/* The rest of Add to Dock, a run-loop turn after the icon script has
   answered: the panel is modal, and starting a modal loop inside WebKit's
   callback would run WebKit's events from within its own callback. */
@interface WAAddToDockJob : NSObject
{
@public
    NSString *url, *title, *iconURL;
}
- (void)finish;
@end

@implementation WAAddToDockJob
- (void)dealloc
{
    [url release]; [title release]; [iconURL release];
    [super dealloc];
}

- (void)finish
{
    NSImage *icon = WAFetchIcon(iconURL);
    NSString *name, *why = nil, *path = nil;

    if (!icon)
        icon = [NSApp applicationIconImage];
    name = WAAskName(WAPlainSpaces(WADefaultName(title, url)), icon, url);
    if (!name)
        return;
    name = WAPlainSpaces(name);
    NS_DURING
        path = WAMakeBundle(name, url, icon, &why);
    NS_HANDLER
        path = nil;
        why = [NSString stringWithFormat:@"%@", [localException reason]];
    NS_ENDHANDLER
    if (!path) {
        NSRunAlertPanel(@"Add to Dock", @"%@", @"OK", nil, nil,
                        why ?: @"The web app couldn't be made.");
        return;
    }
    [[NSDistributedNotificationCenter defaultCenter]
        postNotificationName:WADockKeepNotification
                      object:nil
                    userInfo:[NSDictionary dictionaryWithObject:
                                 [NSArray arrayWithObject:path] forKey:@"paths"]
          deliverImmediately:YES];
    NSLog(@"web app %@ made for %@", path, url);
}
@end

void WAAddToDock(WebView *view, NSString *title, NSWindow *parent)
{
    NSString *pageURL = [view mainFrameURL];
    WAAddToDockJob *job;

    (void)parent;
    if (![pageURL hasPrefix:@"http"]) {
        NSRunAlertPanel(@"Add to Dock", @"Only a website (http or https) can be added to the Dock.",
                        @"OK", nil, nil);
        return;
    }
    job = [[WAAddToDockJob alloc] init];
    job->url = [pageURL copy];
    job->title = [(title ?: @"") copy];
    [view evaluateJavaScript:WAIconScript completionHandler:^(NSString *result, NSError *error) {
        NSString *icon = error ? nil : result;
        /* a JavaScript string can come back quoted */
        if ([icon hasPrefix:@"\""] && [icon hasSuffix:@"\""] && [icon length] >= 2)
            icon = [icon substringWithRange:NSMakeRange(1, [icon length] - 2)];
        job->iconURL = [icon copy];
        [job performSelector:@selector(finish) withObject:nil afterDelay:0];
        [job release];
    }];
}
