# Browser

NextBSD's web browser: a GNUstep app on WebKit (the WPE port with the GNUstep
API, from [nextbsd/WebKit](https://github.com/nextbsd/WebKit) branch `gnustep`).

- Tabs, back/forward/reload/stop, a URL bar that searches when the text isn't
  an address, load progress, per-tab titles and in-page error pages
- Cmd-N / T / W / L / R, Cmd-[ and Cmd-]
- URLs on the command line open in new windows
- `--snapshot <file>` captures the page without showing a window

## Building

Needs `WebKit.framework` in `/System/Library/Frameworks` and its libraries
(GLib, libsoup, GStreamer and the rest) from nextbsd-webkit-support.

    gmake
    gmake install GNUSTEP_INSTALLATION_DOMAIN=LOCAL

## Licence

MIT; see [LICENSE](LICENSE). Imported from pkgdemon/gnustep-browser by its
author and relicensed from LGPL-2.1 to MIT.
