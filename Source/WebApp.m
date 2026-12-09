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

/* What the page says about itself, as JSON: the names it declares (meta
   application-name, apple-mobile-web-app-title, og:site_name), its web app
   manifest, and its icons, largest first (apple-touch-icon without sizes
   counts as 180), SVG left out: NSImage can't draw it. */
static NSString *const WAPageScript =
    @"(function(){function m(s){var e=document.querySelector(s);"
    @"return e?(e.getAttribute('content')||''):'';}"
    @"var ls=document.querySelectorAll('link[rel~=\"icon\"],link[rel~=\"apple-touch-icon\"],"
    @"link[rel~=\"apple-touch-icon-precomposed\"]'),ic=[];"
    @"for(var i=0;i<ls.length;i++){var l=ls[i],s=0;"
    @"var z=(l.getAttribute('sizes')||'').match(/(\\d+)x/);if(z)s=+z[1];"
    @"if(/apple-touch/.test(l.rel)&&!s)s=180;"
    @"if(/svg/i.test(l.type||'')||/\\.svg(\\?|$)/i.test(l.href))continue;"
    @"ic.push({h:l.href,s:s});}"
    @"ic.sort(function(a,b){return b.s-a.s;});"
    @"var mf=document.querySelector('link[rel~=\"manifest\"]');"
    @"return JSON.stringify({names:[m('meta[name=\"application-name\"]'),"
    @"m('meta[name=\"apple-mobile-web-app-title\"]'),m('meta[property=\"og:site_name\"]')],"
    @"manifest:mf?mf.href:'',icons:ic.map(function(x){return x.h;}),"
    @"favicon:location.origin+'/favicon.ico'});})()";

static NSData *WAFetchData(NSString *url)
{
    NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:
                        [NSString stringWithFormat:@"webapp-fetch-%d", getpid()]];
    NSTask *fetch;
    NSData *data = nil;

    if (![url hasPrefix:@"http"])
        return nil;
    fetch = [[NSTask alloc] init];
    [fetch setLaunchPath:@"/usr/bin/fetch"];
    [fetch setArguments:[NSArray arrayWithObjects:@"-q", @"-T", @"10", @"-o", tmp, url, nil]];
    NS_DURING
        [fetch launch];
        [fetch waitUntilExit];
        if ([fetch terminationStatus] == 0)
            data = [NSData dataWithContentsOfFile:tmp];
    NS_HANDLER
        data = nil;
    NS_ENDHANDLER
    [fetch release];
    [[NSFileManager defaultManager] removeFileAtPath:tmp handler:nil];
    return data;
}

static NSImage *WAImageFromData(NSData *data)
{
    NSImage *img = nil;
    const unsigned char *b = [data bytes];
    NSUInteger len = [data length];

    if (len == 0)
        return nil;
    NS_DURING
        img = [[[NSImage alloc] initWithData:data] autorelease];
    NS_HANDLER
        img = nil;
    NS_ENDHANDLER
    if (img && [[img representations] count] > 0 && [img size].width >= 1)
        return img;
    /* An .ico: take the largest image stored in it as PNG (Hacker News's
       favicon.ico is one 256x256 PNG). */
    if (len >= 6 && b[0] == 0 && b[1] == 0 && b[2] == 1 && b[3] == 0) {
        unsigned count = b[4] | (b[5] << 8), best = 0, bestSize = 0;
        NSRange bestRange = NSMakeRange(0, 0);
        for (unsigned i = 0; i < count && 6 + 16 * (i + 1) <= len; i++) {
            const unsigned char *e = b + 6 + 16 * i;
            unsigned w = e[0] ? e[0] : 256;
            uint32_t size = e[8] | (e[9] << 8) | (e[10] << 16) | ((uint32_t)e[11] << 24);
            uint32_t off = e[12] | (e[13] << 8) | (e[14] << 16) | ((uint32_t)e[15] << 24);
            if (off + 8 > len || size > len - off)
                continue;
            if (memcmp(b + off, "\x89PNG\r\n\x1a\n", 8) == 0 && w > bestSize) {
                bestSize = w;
                bestRange = NSMakeRange(off, size);
                best = 1;
            }
        }
        if (best) {
            img = [[[NSImage alloc] initWithData:[data subdataWithRange:bestRange]] autorelease];
            if (img && [[img representations] count] > 0 && [img size].width >= 1)
                return img;
        }
    }
    return nil;
}

/* The first of `urls` that gives an image. */
static NSImage *WAFetchIcon(NSArray *urls)
{
    for (NSString *u in urls) {
        NSImage *img = WAImageFromData(WAFetchData(u));
        if (img)
            return img;
    }
    return nil;
}

/* [size, url] pairs, largest first. */
static NSInteger WALargestFirst(id a, id b, void *context)
{
    (void)context;
    return [[b objectAtIndex:0] compare:[a objectAtIndex:0]];
}

/* A name that fits under a Dock tile, or nil. */
static NSString *WAShortName(id name)
{
    if (![name isKindOfClass:[NSString class]])
        return nil;
    name = [name stringByTrimmingCharactersInSet:
               [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [name length] > 0 && [name length] <= 24 ? name : nil;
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
    /* a title that is a sentence ("Stream and listen to music online for
       free with SoundCloud"): the site's host instead */
    if (![name length] || [name length] > 30) {
        name = [[NSURL URLWithString:url] host];
        if ([name hasPrefix:@"www."])
            name = [name substringFromIndex:4];
    }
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

/* The Add to Dock panel's spacing, as an alert's: the theme's
   AppearanceMetrics.h (nextbsd/nextbsd#871). */
#define WAPanelWidth 420.0
#define WAMargin 24.0		/* METRICS_CONTENT_SIDE_MARGIN, METRICS_ICON_TOP */
#define WABottomMargin 20.0	/* METRICS_CONTENT_BOTTOM_MARGIN */
#define WAIconSide 64.0		/* METRICS_ICON_SIDE */
#define WATextLeft 104.0	/* METRICS_TEXT_LEFT */
#define WATextWidth (WAPanelWidth - WATextLeft - WAMargin)
#define WAFieldHeight 22.0	/* METRICS_TEXT_INPUT_FIELD_HEIGHT */
#define WAButtonWidth 100.0	/* METRICS_BUTTON_MIN_WIDTH */
#define WAButtonHeight 20.0	/* METRICS_BUTTON_HEIGHT */
#define WAButtonGap 12.0	/* METRICS_BUTTON_HORIZ_INTERSPACE */
#define WALabelGap 8.0		/* METRICS_SPACE_8 */
#define WAGroupGap 20.0		/* METRICS_SPACE_20 */
/* The label, the site under it, the field, then the buttons. */
#define WAPanelHeight (WAMargin + 22 + WALabelGap + 18 + WALabelGap \
                       + WAFieldHeight + WAGroupGap + WAButtonHeight \
                       + WABottomMargin)

/* The Add to Dock panel: the icon, the name, Cancel and Add. Returns the
   name, or nil if cancelled. */
static NSString *WAAskName(NSString *name, NSImage *icon, NSString *url)
{
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, WAPanelWidth,
                                                                     WAPanelHeight)
                                                styleMask:NSTitledWindowMask
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
    NSView *cv = [panel contentView];
    NSImageView *iv = [[[NSImageView alloc] initWithFrame:
        NSMakeRect(WAMargin, WAPanelHeight - WAMargin - WAIconSide,
                   WAIconSide, WAIconSide)] autorelease];
    NSTextField *label = [[[NSTextField alloc] initWithFrame:
        NSMakeRect(WATextLeft, WAPanelHeight - WAMargin - 22,
                   WATextWidth, 22)] autorelease];
    NSTextField *site = [[[NSTextField alloc] initWithFrame:
        NSMakeRect(WATextLeft, WAPanelHeight - WAMargin - 22 - WALabelGap - 18,
                   WATextWidth, 18)] autorelease];
    NSTextField *field = [[[NSTextField alloc] initWithFrame:
        NSMakeRect(WATextLeft, WABottomMargin + WAButtonHeight + WAGroupGap,
                   WATextWidth, WAFieldHeight)] autorelease];
    NSButton *add = [[[NSButton alloc] initWithFrame:
        NSMakeRect(WAPanelWidth - WAMargin - WAButtonWidth, WABottomMargin,
                   WAButtonWidth, WAButtonHeight)] autorelease];
    NSButton *cancel = [[[NSButton alloc] initWithFrame:
        NSMakeRect(WAPanelWidth - WAMargin - 2 * WAButtonWidth - WAButtonGap,
                   WABottomMargin, WAButtonWidth, WAButtonHeight)] autorelease];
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
    [site setFont:[NSFont systemFontOfSize:11.0]];	/* small print */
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
    NSString *url, *title, *pageInfo;
}
- (void)finish;
@end

@implementation WAAddToDockJob
- (void)dealloc
{
    [url release]; [title release]; [pageInfo release];
    [super dealloc];
}

- (void)finish
{
    NSDictionary *info = nil, *manifest = nil;
    NSMutableArray *icons = [NSMutableArray array];
    NSString *name = nil, *why = nil, *path = nil, *manifestURL;
    NSImage *icon;
    id v;

    NS_DURING
        info = [NSJSONSerialization JSONObjectWithData:
                   [pageInfo dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    NS_HANDLER
        info = nil;
    NS_ENDHANDLER
    if (![info isKindOfClass:[NSDictionary class]])
        info = nil;
    /* The web app manifest names the app and has its best icons, as when
       a site is installed on a phone. */
    manifestURL = [info objectForKey:@"manifest"];
    if ([manifestURL isKindOfClass:[NSString class]] && [manifestURL length]) {
        NSData *d = WAFetchData(manifestURL);
        NS_DURING
            manifest = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL] : nil;
        NS_HANDLER
            manifest = nil;
        NS_ENDHANDLER
        if (![manifest isKindOfClass:[NSDictionary class]])
            manifest = nil;
    }
    name = WAShortName([manifest objectForKey:@"short_name"]);
    if (!name)
        name = WAShortName([manifest objectForKey:@"name"]);
    v = [info objectForKey:@"names"];
    if (!name && [v isKindOfClass:[NSArray class]])
        for (id n in v)
            if ((name = WAShortName(n)))
                break;
    if (!name)
        name = WADefaultName(title, url);

    /* Icons: the manifest's largest first, then the page's, then
       /favicon.ico; SVG is left out, as NSImage can't draw it. */
    v = [manifest objectForKey:@"icons"];
    if ([v isKindOfClass:[NSArray class]]) {
        NSMutableArray *sized = [NSMutableArray array];
        for (NSDictionary *ic in v) {
            NSString *src, *sizes, *type;
            NSURL *u;
            if (![ic isKindOfClass:[NSDictionary class]])
                continue;
            src = [ic objectForKey:@"src"];
            sizes = [ic objectForKey:@"sizes"];
            type = [ic objectForKey:@"type"];
            if (![src isKindOfClass:[NSString class]]
                || ([type isKindOfClass:[NSString class]] && [type rangeOfString:@"svg"].location != NSNotFound)
                || [[[src pathExtension] lowercaseString] isEqualToString:@"svg"])
                continue;
            u = [NSURL URLWithString:src relativeToURL:[NSURL URLWithString:manifestURL]];
            if (!u)
                continue;
            [sized addObject:[NSArray arrayWithObjects:
                [NSNumber numberWithInt:[sizes isKindOfClass:[NSString class]] ? [sizes intValue] : 0],
                [u absoluteString], nil]];
        }
        [sized sortUsingFunction:WALargestFirst context:NULL];
        for (NSArray *e in sized)
            [icons addObject:[e objectAtIndex:1]];
    }
    v = [info objectForKey:@"icons"];
    if ([v isKindOfClass:[NSArray class]])
        for (id u in v)
            if ([u isKindOfClass:[NSString class]] && ![icons containsObject:u])
                [icons addObject:u];
    v = [info objectForKey:@"favicon"];
    if ([v isKindOfClass:[NSString class]] && ![icons containsObject:v])
        [icons addObject:v];
    if ([icons count] == 0)
        [icons addObject:[[NSURL URLWithString:@"/favicon.ico"
                               relativeToURL:[NSURL URLWithString:url]] absoluteString]];

    icon = WAFetchIcon(icons);
    if (!icon)
        icon = [NSApp applicationIconImage];
    name = WAAskName(WAPlainSpaces(name), icon, url);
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
    [view evaluateJavaScript:WAPageScript completionHandler:^(NSString *result, NSError *error) {
        job->pageInfo = [(error ? @"" : (result ?: @"")) copy];
        [job performSelector:@selector(finish) withObject:nil afterDelay:0];
        [job release];
    }];
}
