# Sophos Browser

**Sophos** for short.

A deliberately small, fast browser for macOS, built natively on **WKWebView** — the same engine Safari uses — in Swift and AppKit. No Electron, no Chromium bundle, no third-party dependencies, no telemetry.

## Build & run

```bash
./build.sh
open "Sophos Browser.app"
```

Needs macOS 13+ and the Xcode Command Line Tools (`xcode-select --install`). The bundle is ad-hoc signed, so the very first launch may need **right-click → Open** (or System Settings → Privacy & Security → Open Anyway).

Regenerate the artwork (needs the source image saved as `new-icon.png`):

```bash
mkdir -p .build
swiftc -O Tools/make-icon.swift -o .build/make-icon
swiftc -O Tools/make-mark.swift -o .build/make-mark

# trims the flat background, rebuilds a macOS squircle with transparent
# corners and bakes the shadow
.build/make-icon new-icon.png AppIcon.iconset && iconutil -c icns AppIcon.iconset -o AppIcon.icns

# pulls the glyph back out of the icon for the sidebar and the start page
.build/make-mark AppIcon.icns Resources
```

## What makes it fast

Measured on this machine (Apple silicon):

| Metric | Value |
| --- | --- |
| App bundle size | 2.0 MB |
| Process start → window on screen | 180–210 ms (varies with system load) |
| Same, restoring an 8-tab session | 223–243 ms |
| First page after the warm-up | 71–75 ms (engine-only, cold: 112–267 ms) |
| Tab switch, 20 tabs open | 0.67–0.75 ms (was 11.6–11.8 ms) |
| New tab, 12 tabs open (sidebar included) | 0.8 ms (was 6.9 ms) |
| Typing, 600 history entries | 0.07 ms per keystroke (was 2.2 ms) |
| Repaint of the start page | 0.01 ms (the glow was 8.5 ms) |

For context, of those ~175 ms: ~105 ms is macOS/AppKit startup before any of our code runs, ~60 ms is creating the first window and its views, ~18 ms is showing it. WebKit no longer appears in that path at all.

Where the time goes back:

- **No web engine at launch.** A tab builds its `WKWebView` only when it has a page to render, so the start page and brand-new tabs cost nothing. (Lazy web views alone took launch from ~220 ms to ~170 ms.)
- **Tabs keep that web view once created.** Switching tabs is a visibility flip — never a reload, never a re-fetch.
- **Restored tabs don't load at launch.** Only the selected tab fetches anything; the rest load the first time you activate them.
- **The start page is native AppKit.** No HTML, no network request, no web content process — it appears with the window.
- **Autocomplete runs off a prepared in-memory history index**: every entry's url, title and host are kept lowercased as UTF-8, so a keystroke scans 600 entries in ~0.07 ms rather than re-parsing and re-lowercasing them (~2 ms). History is written on a 3-second debounce, so typing never waits on disk.
- **Sidebar rows are reused.** A new tab, a close or a switch re-keys the existing row views instead of tearing the list down; building one costs 0.34 ms, so a new tab went from 6.9 ms to 0.8 ms.
- **One shared WebKit process pool** across tabs, and one `WKWebViewConfiguration` copied per tab.
- **The engine is warmed 0.4 s after the window appears**, once per process: a throwaway `WKWebView` connects to a closed port on `127.0.0.1`. Nothing leaves the machine, but it costs the WebContent and Networking processes their startup, so the first real page comes up in ~70 ms instead of 110–270 ms. Doing it after the window is up keeps it out of the launch path.
- **The start-page glow is rasterised once**, at half resolution, and blitted afterwards — the surface is a blur, so upscaling is invisible and a repaint is 0.01 ms instead of 8.5 ms. The mark is likewise cached per size and appearance rather than resampling its 512 px source on every draw.
- **Liquid Glass costs nothing at launch**: three `NSGlassEffectView` layers measure a median 192 ms to a visible window against 194 ms with them switched off, so the effect is left on by default.
- No blocking work on the main thread after launch, and no subresource filter lists to download.

## Settings

Every preference lives in one window: **Sophos → Settings…** (`⌘,`) or the gear at the right of the toolbar.

- **Appearance** — the start-page wallpaper (the automatic canvas, the **Aurora** and **Deep** gradients, or one of your own photos), **Liquid Glass** chrome, and the compact sidebar switch.
- **Search** — the default search engine: Google, DuckDuckGo, Brave, Startpage, Kagi, Ecosia, Bing, plus custom engines (a name and a URL template with `%s`). Add and remove them here; the choice persists across launches and the start page and address bar follow it.
- **General** — restore the last session's tabs on launch, show or hide the sidebar.
- **Privacy** — clear browsing history (what feeds address bar suggestions), and clear website data (cookies, caches, local storage).

## Keyboard

| Shortcut | Action |
| --- | --- |
| `⌘T` | New tab |
| `⌘W` | Close tab |
| `⌘R` | Reload / stop |
| `⌘[` / `⌘]` | Back / forward |
| `⌘⇧[` / `⌘⇧]` | Previous / next tab |
| `⌘1` … `⌘8` | Jump to that tab |
| `⌘9` | Jump to the last tab |
| `⇧⌘T` | Reopen the last closed tab |
| `⌘+` / `⌘-` / `⌘0` | Zoom in / out / reset |
| `⌘⇧S` | Show / hide the sidebar |
| `⌘,` | Settings |
| `⌘N` | New window |
| `⌘↩` or `⇧↩` in the address bar | Open in a new tab |
| `↑` `↓` / `Esc` | Move through suggestions / dismiss |
| `⌃⌘F` | Full screen |

## Interaction details

- The start page search box autofills from history as you type, offering the matching pages and the search itself under the pill: `↑` `↓` to choose, `Enter` to open, `Esc` to dismiss. Address-bar suggestions work the same way.
- Clicking anywhere in the address pill starts editing and selects the whole URL, the way Chrome does.
- The address bar shows `example.com` rather than `https://example.com/` until you focus it. There is no ⌘L: the field is clicked, and it selects the whole URL when it is not already being edited.
- A failed navigation shows a native card — what went wrong plus **Try Again** — instead of a blank page, and the address is preserved for the retry.
- The sidebar's trailing edge is a drag handle: pull it to set the width (84–420 pt). Drag it in past ~110 pt and it collapses into an icon rail — favicons only, tab titles on hover, the mark and new-tab button stacked in the header. The rail is as wide as the window buttons need, so the traffic lights sit inside it rather than over its edge. Release snaps it to the rail or to the narrowest width that still fits a title, so you never get a useless in-between. The width is remembered between launches.
- Wallpapers cover the start page only: web pages keep their own background. Photos are copied into `~/Library/Application Support/Sophos Browser/Wallpaper`, so moving or deleting the original changes nothing, and a scrim keeps the search pill legible over any image.
- Liquid Glass (`NSGlassEffectView`) frosts the sidebar, toolbar and address pill on macOS 26 or later. It is layered over the existing surfaces rather than replacing them, so turning it off — or running an older macOS — gives exactly the previous look.
- Window size and position are remembered between launches.
- Zoom is browser-wide and carries over to newly opened tabs.

## Design

Zen's calm — a soft, near-white canvas, translucent vertical sidebar, muted type, soft rounded tab rows — crossed with Google's clarity: white surfaces, generous space, one blue accent, and a single centred search pill. On macOS 26 and later the chrome picks up Liquid Glass; the start page can carry one of the two built-in gradients or your own photo.

All of it comes from the mark itself: the deep `#4170AA` stroke is the accent, the `#81B6EF` highlight is the same accent in dark mode, and the mark's `#F7F8FA` body is the canvas. The same artwork is the Dock icon, the sidebar mark and the start page mark — `Tools/make-mark.swift` pulls it straight out of `AppIcon.icns`, so the three can never drift apart.

## On purpose, not included

Extensions, bookmarks, profiles, sync, private mode, and in-page search. This is a fast window onto the web with tabs and the search engine you pick.

Downloads from links go to `~/Downloads` and are revealed in Finder when finished.

## Layout

```
Sources/
  main.swift                   entry point
  AppDelegate.swift            lifecycle, menu bar, launch metric
  BrowserWindowController.swift sidebar, tabs, address bar, session restore
  SettingsWindow.swift         settings window: search engines, toggles, privacy
  BrowserTab.swift             WKWebView tab, navigation, JS dialogs, downloads
  NewTabView.swift             native start page
  ErrorOverlay.swift           failed-load card with retry
  SuggestionPanel.swift        address-bar autocomplete dropdown
  SearchEngine.swift           engines, address resolution, session store
  History.swift                history + suggestion ranking
  Favicon.swift                async favicon cache
  Theme.swift                  palette and custom controls
Tools/make-icon.swift          composes AppIcon.icns from new-icon.png
Tools/make-mark.swift          extracts the in-app mark into Resources/
```
