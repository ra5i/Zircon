# Stock Safari reproduction plan (GitHub release pages)

Status: the plan is written, and the reduced fixture has run in the iOS 16.1 simulator. **Nothing has run on the iPhone yet.** Run everything below on the phone **before** any Zircon Safari component is installed or turned on.

## 0. Make sure Safari is stock

- Settings → Safari → Extensions must show **no extensions turned on**. Record the list. The iOS 16.1 simulator still has the earlier Zircon Safari extension (`org.zircon.safari`). With that extension present, the fixture's CSS `@media` row reads `(min-width: 0px)` instead of the original range rule, so that run is **not** a stock baseline.
- Content blockers: off. Record any profile or VPN filter that might be installed ([GitHub supported browsers](https://docs.github.com/en/get-started/using-github/supported-browsers) names local filters as a cause).
- Record the following, then keep the raw output only in the private workspace (`ZIRCON/data/local/othertweaks/`):

```sh
# on the phone, as mobile or root (bootstrap shell)
uname -a
sysctl hw.machine hw.model
plutil -p /System/Library/CoreServices/SystemVersion.plist   # ProductVersion, ProductBuildVersion
ls -la /var/jb; readlink /var/jb                              # rootless/roothide root, if present
dpkg -l | grep -iE 'dopamine|roothide|ellekit|libhooker|substitute|trollstore'
ls /System/Library/Frameworks/WebKit.framework /System/Library/Frameworks/JavaScriptCore.framework
plutil -p /System/Library/Frameworks/WebKit.framework/Info.plist | grep -E 'CFBundleVersion|ShortVersion'
```

## 1. Reduced fixture (engine features)

`othertweaks/safari/repro/features.html` checks range media query syntax (both `matchMedia` and the parsed CSS rule text), `HTMLScriptElement.supports('importmap')`, and a bare-specifier import through an import map.

Serve it from the Mac on the same network, open it on the phone and take a screenshot. Before you open it, write down the Mac's address yourself:

```bash
cd othertweaks/safari/repro && /usr/bin/python3 -I -m http.server 8765
```

The `.../mod.js` line in the server log shows whether the import map resolved, which is evidence that doesn't depend on the page's own display.

Result in the iOS 16.1 simulator (Safari 16.1, user agent `iPhone OS 16_1`), 2026-12-08, **with the old extension present**:

| Check | Result |
|---|---|
| `matchMedia("(width >= 0px)").media` | `not all` (rejected by the engine) |
| `@media (width >= 0px)` rule as parsed | `(min-width: 0px)`, so the old extension rewrote it, which proves the original was rejected |
| `HTMLScriptElement.supports('importmap')` | `false` |
| Import map bare specifier | `TypeError: Module specifier, 'zr-mod' does not start with "/", "./", or "../"`, and `mod.js` was never requested |

Both are listed among the [Safari 16.4 features](https://webkit.org/blog/13966/webkit-features-in-safari-16-4/): media query range syntax and JavaScript import maps. These results are only expected to reproduce on iOS 16.1.2 or 16.3. They become device facts only once the phone shows them.

## 2. GitHub release pages (release flows)

Use a logged-out private tab first, then the user's normal tab, and record which is which. Never clear Safari data as a first step. If state has to be cleared later, take a private snapshot first.

For each case, record the URL, the UTC time, the account state, the OS build, the WebKit `CFBundleVersion`, the exact taps, a first screenshot and the final state. For console exceptions, failed requests (status and timing) and a redacted network trace, use Web Inspector over USB: on the phone turn on Settings → Safari → Advanced → Web Inspector, and on the Mac use Safari → Develop → [iPhone]. Whether Mac Safari 26 can inspect iOS 16 Safari is **untested**, so record whether it attaches.

1. Open `https://github.com/ra5i/Zircon/releases`. Does the list finish loading? Record any lasting spinner and how long it lasts.
2. Expand **Assets** on the latest release.
3. Tap an asset. Does a download start, and does it finish? Compare the downloaded file's size and SHA-256 with the release asset, and show the checksum on the Mac.
4. Go to the next page, a tag link, a commit link, and the repository Code tab.
5. Go back and forward between them, reload, and check where the page returns to after scrolling.
6. Tap the header menu and any dialog, and note which taps have no effect.
7. Open `https://github.github.com/browser-support/` and save its feature table as it appears on the phone.

## 3. Look for the cause, in this order

Server or network, cached assets, content blocking, JavaScript parse or runtime errors (look for the `Module specifier ... does not start with` error that import maps cause), missing web APIs, event dispatch, layout and hit testing, storage and service workers, compositor, process termination.

When an engine-level cause is confirmed, add its reduced case next to `features.html`, before any fix is written.

## Known boundary

GitHub's CSP allows scripts only from its own asset host. A page-side shim for import maps would have to load rewritten modules from `blob:` URLs, which means getting around the site's CSP, and that is out of scope. Only an engine that implements import maps natively (Track A) or a targeted engine backport (Track C) can fix this case.
