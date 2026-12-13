/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: MIT
 */

#import "PageZoom.h"
#import "BrowserWindowController.h"
#import "BrowserTab.h"
#import "BrowserFeatures.h"

/* Safari's steps. */
static const double zoomSteps[] = {
    0.5, 0.75, 0.85, 1.0, 1.15, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0
};
#define ZOOM_STEPS (sizeof(zoomSteps) / sizeof(zoomSteps[0]))

static NSString *siteOf(WebView *w)
{
    NSString *host = [[NSURL URLWithString:[w mainFrameURL]] host];
    return [host length] ? [host lowercaseString] : nil;
}

static double zoomFor(NSString *site)
{
    if (!site) return 1.0;
    NSDictionary *all = [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"PageZoom"];
    id z = [all objectForKey:site];
    double v = [z respondsToSelector:@selector(doubleValue)] ? [z doubleValue] : 1.0;
    return (v >= zoomSteps[0] && v <= zoomSteps[ZOOM_STEPS - 1]) ? v : 1.0;
}

static void setZoomFor(NSString *site, double z)
{
    if (!site) return;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary:
                                   [ud dictionaryForKey:@"PageZoom"] ?: [NSDictionary dictionary]];
    if (z == 1.0)
        [all removeObjectForKey:site];
    else
        [all setObject:[NSNumber numberWithDouble:z] forKey:site];
    [ud setObject:all forKey:@"PageZoom"];
}

/* 1.0 takes away only a zoom Browser set, leaving a page's own alone.
 * Before the page has its root element, wait for it. */
static void setPageZoom(WebView *w, double z)
{
    NSString *script = [NSString stringWithFormat:
        @"(function(z){function a(){var d=document.documentElement;if(!d)return;"
         "if(z===1){if(window.__nbZoom){d.style.zoom='';window.__nbZoom=0;}return;}"
         "d.style.zoom=String(z);window.__nbZoom=z;}"
         "a();if(document.readyState==='loading')"
         "document.addEventListener('DOMContentLoaded',a);})(%g)", z];
    [w evaluateJavaScript:script completionHandler:nil];
}

void PZApplyZoom(WebView *w)
{
    double z = zoomFor(siteOf(w));
    setPageZoom(w, z);
}

@implementation BrowserWindowController (Zoom)

- (void)_zoomStep:(int)step
{
    WebView *w = [[self _currentTab] webView];
    if (!w) return;
    NSString *site = siteOf(w);
    double z = zoomFor(site);
    unsigned i, at = 3;
    for (i = 0; i < ZOOM_STEPS; i++)
        if (zoomSteps[i] <= z + 0.001) at = i;
    if (step > 0 && at + 1 < ZOOM_STEPS) at++;
    else if (step < 0 && at > 0) at--;
    else if (step == 0) at = 3;
    z = zoomSteps[at];

    setZoomFor(site, z);
    setPageZoom(w, z);
    [[self statusField] setStringValue:
        [NSString stringWithFormat:@"Zoom %d%%", (int)(z * 100 + 0.5)]];
}

- (void)browserZoomIn:(id)sender     { (void)sender; [self _zoomStep:1]; }
- (void)browserZoomOut:(id)sender    { (void)sender; [self _zoomStep:-1]; }
- (void)browserActualSize:(id)sender { (void)sender; [self _zoomStep:0]; }

@end
