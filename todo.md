# Sophos Browser — child-friendly top-100 render audit

Audited **7–8 December 2026** · 100 destinations · WebKit (`WKWebView`), the same engine Sophos uses.

**Result: 81 render, 10 render with issues, 9 fail.** (First pass, before the fix below: 80 / 8 / 12.)

The P0 user-agent fix from the first pass has now been **applied to `Sources/BrowserTab.swift`**, and all 100 sites were re-measured afterwards in the real app code. Only that one source file was changed.

## What was fixed, and what it bought

```swift
// BrowserTab.makeConfiguration()
config.applicationNameForUserAgent = "Version/17.4 Safari/605.1.15"
```

`applicationNameForUserAgent` is *appended* to WebKit's default desktop string, so every site now sees a normal Safari identity:

```
Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15
```

That string was confirmed from `navigator.userAgent` inside the page on every one of the 100 loads.

| Site | Before | After |
|---|---|---|
| ABCmouse | 0 characters of body text | **4,144 characters**, page renders normally |
| YouTube Kids | *"please get a parent to update your browser"* | the normal *"Get a parent to unlock the app"* gate |
| YouTube | 29 chars, app shell | 29 chars, app shell — **unchanged**, so the UA was not its problem |

`./build.sh` compiles and signs the app cleanly with the change. This is the whole of the P0 item: one line, no other behaviour touched.

## How this was checked

- The audit now drives the **real `BrowserWindowController` and `BrowserTab`** — the same code that ships — compiled from `Sources/` into a test binary, in a **visible 1240×820 window** with the app's default **persistent** cookie store, one fresh tab per site.
- Configuration is therefore exactly the app's: content JavaScript on, autoplay allowed, fullscreen enabled, and (now) the Safari user agent. App Nap is disabled during the run, otherwise the measure timers fire minutes late and the results are silently wrong.
- HTTP status was read from the **main frame only**; after the page went quiet it settled 5 s, was scrolled to the bottom to trigger lazy images, then measured: title, `innerText` length, image failures, the live user agent, and a text snippet to identify consent/verification walls.
- Every row was checked so the measured web view's URL actually matches the site requested — the two that disagree (`dkfindout.com`, `hourofcode.com`) are genuine redirects, listed below.
- This is a **DOM/text check, not a pixel comparison**: no screenshots, and no interaction — cookie choices, age gates, logins, video playback and games were not clicked.

## Fix list

### P0 — done

- [x] **Safari-compatible user agent in `BrowserTab.makeConfiguration()`.** Applied and verified; ABCmouse went from blank to fully rendered. See the table at the top.

### P1 — blocked, gated or gone

- [ ] **Smithsonian is behind a bot check, not broken.** `si.edu` and `si.edu/kids` now return 200 but only *"REQUEST VERIFICATION — Please continue when verification is complete."* (112 chars). Nothing in the browser can clear that; it needs a real, interactive visit to confirm, and if it persists the right fix is to surface the block (`ErrorOverlay` already exists) instead of a near-blank page.
- [ ] **`nspcc.org.uk` and `childline.org.uk` are refused at the edge.** NSPCC returns *"Sorry, you have been blocked"*; Childline returns a **Cloudflare 500 error box** — it is their own error page, not a rendering fault and not a user-agent problem (both behave the same to `curl`).
- [ ] **`archive.org` boots but paints nothing.** No longer dismissible as an offscreen/cookie artefact: with a persistent store, in a visible window, the Lit app loads its chunks, defines `<app-root>`, fires its API calls and logs **no JavaScript errors** — yet `<app-root>` stays empty and `innerText` is 0. Server HTML is a 2.2 KB shell, so the whole page is client-rendered. Worth a bug report to the Internet Archive; there is no browser-side switch for it.
- [ ] **`storyweaver.org.in` fails on its own assets.** Console shows the module preloads for `index.C8snPqFL.js` and `index-CYh1T4Sd.css` failing, then Vite's *"Unable to preload CSS"* error; only "Back to Home" (12 chars) survives. Its deployed manifest does not match what the server serves — a site-side deploy bug.
- [ ] **YouTube needs a signed-in profile, not a rendering fix.** Still the shell only (29 chars, 6/6 images), exactly as before the UA change. A fresh persistent profile has no Google consent cookie, so it renders the signed-out frame and no video feed.
- [ ] **YouTube Kids needs a parent sign-in by design.** The "update your browser" wall is gone; what remains is the normal *"Get a parent to unlock the app"* gate. Expect this for every child on first run.

### P2 — retired destinations, with verified replacements

Each replacement below was loaded and measured today; see the table at the end.

**Decided 14 December 2026.** Where a replacement is named below, that URL is the
final choice: MetKids → `metmuseum.org/learn/kids-and-families` (the Tate
alternative is not needed), Youngzine → `sciencejournalforkids.org`,
Wonderopolis → `thekidshouldseethis.com`, National Gallery Kids →
`nga.gov/educational-resources`. DK Find Out, Nickelodeon, Nick Jr and Cartoon
Network have no kid-facing page left to link to, so they stay retired.
**Nothing is applied in the app yet:** Sophos carries no destination list — the
start page is one search pill, and `Sources/` holds no site table — so these
swaps land when such a list is added. The one open question is the child-mode
decision at the end of this section.

- [ ] **MetKids** (`metkids.metmuseum.org`, DNS no longer resolves) → **`metmuseum.org/learn/kids-and-families`** (2,014 chars) or **`tate.org.uk/kids`** (1,744 chars, cookie banner first).
- [ ] **Youngzine** (`youngzine.org`, connection timeout, 0 bytes) → **`sciencejournalforkids.org`** (4,518 chars).
- [ ] **Wonderopolis** (`wonderopolis.org` closed; redirects to a Families Learning closure post) → **`thekidshouldseethis.com`** (4,490 chars).
- [ ] **National Gallery Kids** (`nga.gov/kids` redirects to the general calendar) → **`nga.gov/educational-resources`** (4,860 chars).
- [ ] **DK Find Out** → `dkfindout.com` redirects to `dk.com/pages/dk-learning`, which now reads *"The DK Learning website has now closed."* There is no replacement DK kids site; the nearest in-list substitute is **Britannica Kids** (#7).
- [ ] **Nickelodeon / Nick Jr** → every regional variant (`nick.com`, `nickjr.com`, `nickjr.co.uk`, `nick.com.au`) collapses to `nick.com/global`, a single 1,062-character page. There is no Nick Jr site left to link to.
- [ ] **Cartoon Network** → `cartoonnetwork.com` (AU), `.co.uk` and `cartoonnetworkhq.com` all redirect to YouTube channels (`@cartoonnetworkau`, `@cartoonnetworkuk`, `@CartoonNetworkAfrica`) with 21–29 of 23–31 images failing. Treat as retired.
- [ ] **Decide what "child-friendly" means for Sophos.** This list is child-*appropriate destinations*, not a filtered web. It still includes YouTube, Poki, Friv, Miniclip, Roblox and Nick, which have open search, ads and unmoderated content. A curated allowlist / child mode is a product decision, not a rendering fix.

### P3 — site-side polish

- [ ] Images that WebKit loses on otherwise-fine pages: `mathplayground.com` (42/66), `storylineonline.net` (138/434 — matters, these are the book covers), `ixl.com` (29/79), `artsandculture.google.com` (9/9 `<img>`), `dk.com` (17/41), `youtube.com/@cartoonnetworkau` (21/23). Mostly ad slots and lazy placeholders, but Storyline Online and Google Arts are worth a second look.
- [ ] `gutenberg.org` and `readworks.org` both loaded cleanly on the first attempt this time (3,306 and 2,704 chars); the earlier 504 and 28 s timeout were network noise, as suspected.
- [ ] `kids.britannica.com` also loaded first time (506 chars, 1/10 images) — the earlier Cloudflare 403 was flakiness, not a bug.

## The 100 sites

`✅` rendered · `⚠️` rendered with issues · `❌` failed. Visible text is the measured `innerText` length in characters after settling; a low number is only a problem where the page is not intentionally a search box or a canvas app. "(cap)" means the page was still loading assets at the 18 s ceiling but had already painted.

| # | Site | URL | Result | Evidence / note |
|---:|---|---|---|---|
| 1 | Google | google.com | ✅ | 169 chars, search box renders; the 6 failed images are lazy placeholders |
| 2 | DuckDuckGo | duckduckgo.com | ✅ | 7,485 chars |
| 3 | Bing | bing.com | ✅ | 1,720 chars |
| 4 | Wikipedia | wikipedia.org | ✅ | 1,605 chars, portal |
| 5 | Simple English Wikipedia | simple.wikipedia.org | ✅ | 8,481 chars |
| 6 | Encyclopaedia Britannica | britannica.com | ✅ | 4,552 chars |
| 7 | Britannica Kids | kids.britannica.com | ✅ | 506 chars, 1/10 images — loaded first time |
| 8 | DK Find Out | dkfindout.com | ⚠️ | → `dk.com/pages/dk-learning`, now a *"site has closed"* notice; 17/41 images failed |
| 9 | Wolfram Alpha | wolframalpha.com | ✅ | 1,257 chars |
| 10 | Internet Archive | archive.org | ❌ | App boots, no JS errors, `<app-root>` stays empty — 0 chars |
| 11 | Khan Academy | khanacademy.org | ✅ | 6,460 chars, 1/44 images |
| 12 | PBS Kids | pbskids.org | ✅ | 360 chars, JS video carousel |
| 13 | ABCya | abcya.com | ✅ | 2,867 chars |
| 14 | Starfall | starfall.com | ✅ | → `/h/`; 3,167 chars |
| 15 | Coolmath4Kids | coolmath4kids.com | ✅ | 1,240 chars |
| 16 | Coolmath Games | coolmathgames.com | ✅ | 11,917 chars |
| 17 | Math Playground | mathplayground.com | ⚠️ | 2,643 chars of content; 42/66 images failed (ad slots) |
| 18 | Scratch | scratch.mit.edu | ✅ | 1,910 chars |
| 19 | Code.org | code.org | ✅ | → `/en-US`; 7,456 chars |
| 20 | Tynker | tynker.com | ✅ | 8,200 chars |
| 21 | Duolingo | duolingo.com | ✅ | 2,280 chars |
| 22 | IXL | ixl.com | ✅ | Geo → `au.ixl.com`; 4,918 chars, 29/79 images |
| 23 | Prodigy | prodigygame.com | ✅ | → `/main-en`; 5,049 chars |
| 24 | Kahoot | kahoot.com | ✅ | Geo → `/en-GB/`; 3,465 chars |
| 25 | Quizlet | quizlet.com | ✅ | 2,501 chars (cookie notice first) |
| 26 | BrainPOP | brainpop.com | ✅ | → `/discover`; 2,529 chars |
| 27 | BrainPOP Jr | jr.brainpop.com | ✅ | 986 chars |
| 28 | Education.com | education.com | ✅ | 3,753 chars, 3/27 images |
| 29 | Scholastic | scholastic.com | ✅ | → `/home`; 3,275 chars |
| 30 | Funbrain | funbrain.com | ✅ | 1,873 chars |
| 31 | ABCmouse | abcmouse.com | ✅ | **0 → 4,144 chars with the Safari UA**; 2/45 images |
| 32 | SplashLearn | splashlearn.com | ✅ | Geo → `au.splashlearn.com`; 5,199 chars |
| 33 | K5 Learning | k5learning.com | ✅ | 787 chars |
| 34 | Toy Theater | toytheater.com | ✅ | 2,189 chars |
| 35 | PhET | phet.colorado.edu | ✅ | 1,719 chars |
| 36 | CK-12 | ck12.org | ✅ | → `/student/`; 778 chars, 1/50 images |
| 37 | Tinkercad | tinkercad.com | ✅ | 2,832 chars |
| 38 | Hour of Code | hourofcode.com | ✅ | → `hourofai.org` (rebrand); 8,984 chars |
| 39 | Sheppard Software | sheppardsoftware.com | ✅ | 9,835 chars, 510 images (cap) |
| 40 | NASA | nasa.gov | ✅ | 3,103 chars |
| 41 | NASA Space Place | spaceplace.nasa.gov | ✅ | 548 chars, 1/23 images |
| 42 | NASA Kids' Club | nasa.gov/kidsclub | ✅ | → `/learning-resources/nasa-kids-club/`; 2,160 chars |
| 43 | National Geographic | nationalgeographic.com | ✅ | 9,745 chars, 1/47 images |
| 44 | Nat Geo Kids | natgeokids.com | ✅ | 525 chars |
| 45 | Smithsonian | si.edu | ❌ | 112 chars: *"REQUEST VERIFICATION"* bot check (HTTP 200, no content) |
| 46 | AMNH | amnh.org | ✅ | 2,524 chars, 4/13 images |
| 47 | Monterey Bay Aquarium | montereybayaquarium.org | ✅ | 4,591 chars (cap) |
| 48 | San Diego Zoo Kids | kids.sandiegozoo.org | ✅ | → `sdzwildlifeexplorers.org`; 1,882 chars |
| 49 | National Zoo | nationalzoo.si.edu | ✅ | 3,029 chars |
| 50 | KidsHealth | kidshealth.org | ✅ | 1,041 chars |
| 51 | Science News Explores | snexplores.org | ✅ | 5,885 chars (cap) |
| 52 | BBC Bitesize | bbc.co.uk/bitesize | ✅ | 7,988 chars |
| 53 | HowStuffWorks | howstuffworks.com | ✅ | 4,702 chars |
| 54 | YouTube Kids | youtubekids.com | ⚠️ | UA wall gone; now the normal *"Get a parent to unlock the app"* gate (42 chars) |
| 55 | YouTube | youtube.com | ⚠️ | Shell only, 29 chars, 6/6 images — signed-out state, unchanged by the UA fix |
| 56 | Disney | disney.com | ✅ | Geo → `disney.com.au`; 1,931 chars, 7/25 images |
| 57 | Nickelodeon | nick.com | ⚠️ | → `nick.com/global`; regional sites gone (1,062 chars) |
| 58 | Nick Jr | nickjr.com | ⚠️ | → `nick.com/global`; no Nick Jr landing page exists |
| 59 | Cartoon Network | cartoonnetwork.com | ⚠️ | AU redirects to `youtube.com/@cartoonnetworkau`; 21/23 images failed |
| 60 | LEGO | lego.com | ✅ | Geo/age gate → `/en-au`; 5,242 chars |
| 61 | LEGO Kids | lego.com/en-us/kids | ✅ | → `kids.lego.com/en-us`; 577 chars (cap) |
| 62 | Minecraft | minecraft.net | ✅ | → `/en-us`; 5,256 chars, 2/224 images (cap) |
| 63 | Roblox | roblox.com | ✅ | 1,315 chars |
| 64 | Poki | poki.com | ✅ | 11,958 chars, 1/442 images |
| 65 | Friv | friv.com | ✅ | 6,256 chars |
| 66 | Miniclip | miniclip.com | ✅ | 3,312 chars |
| 67 | Animal Jam | animaljam.com | ✅ | → `/en`; 741 chars |
| 68 | Google Doodles | google.com/doodles | ✅ | → `doodles.google`; 2,208 chars |
| 69 | CBeebies | bbc.co.uk/cbeebies | ✅ | → `cbeebies.com`; 2,880 chars |
| 70 | ABC Kids | abc.net.au/abckids | ✅ | 3,894 chars |
| 71 | CBC Kids | cbckids.ca | ✅ | → `cbc.ca/kids`; 899 chars |
| 72 | Open Library | openlibrary.org | ✅ | 2,623 chars |
| 73 | Project Gutenberg | gutenberg.org | ✅ | 3,306 chars — clean first pass |
| 74 | Storyline Online | storylineonline.net | ⚠️ | 391 chars; 138/434 images failed — these are the book covers |
| 75 | StoryWeaver | storyweaver.org.in | ❌ | 12 chars ("Back to Home"); its JS/CSS preloads fail |
| 76 | ReadWorks | readworks.org | ✅ | 2,704 chars (cap) — clean first pass |
| 77 | Newsela | newsela.com | ✅ | 15,500 chars, 1/160 images |
| 78 | DOGOnews | dogonews.com | ✅ | 2,695 chars |
| 79 | TIME for Kids | timeforkids.com | ✅ | 1,824 chars |
| 80 | Youngzine | youngzine.org | ❌ | Server unreachable — connection timeout, 0 bytes |
| 81 | Common Sense Media | commonsensemedia.org | ✅ | 2,697 chars |
| 82 | Be Internet Awesome | beinternetawesome.withgoogle.com | ✅ | Geo → `/en_au`; 2,524 chars |
| 83 | Weather.com | weather.com | ✅ | Geo redirect to Perth forecast; 2,418 chars |
| 84 | Google Arts & Culture | artsandculture.google.com | ⚠️ | 6,415 chars of text, but 9/9 `<img>` failed |
| 85 | Wonderopolis | wonderopolis.org | ❌ | Closed; redirects to a Families Learning closure post (1,763 chars) |
| 86 | MetKids | metkids.metmuseum.org | ❌ | DNS no longer resolves; tab lands on `about:blank` |
| 87 | The Louvre | louvre.fr/en | ✅ | 2,583 chars (cap) |
| 88 | British Museum | britishmuseum.org | ✅ | 6,395 chars, 14/33 images (cap) |
| 89 | National Gallery Kids | nga.gov/kids | ⚠️ | Redirects to the general `/calendar`; kids page retired |
| 90 | Smithsonian Kids | si.edu/kids | ❌ | Same *"REQUEST VERIFICATION"* wall as #45 |
| 91 | Childline | childline.org.uk | ❌ | Cloudflare **500 error box** — *"Sorry, something's gone wrong"* |
| 92 | NSPCC | nspcc.org.uk | ❌ | *"Sorry, you have been blocked"* at the edge |
| 93 | PBS LearningMedia | pbslearningmedia.org | ✅ | 3,403 chars |
| 94 | Nat Geo Education | education.nationalgeographic.org | ✅ | 4,647 chars |
| 95 | ScratchJr | scratchjr.org | ✅ | 993 chars |
| 96 | CodeMonkey | codemonkey.com | ✅ | 9,977 chars |
| 97 | TypingClub | typingclub.com | ✅ | 3,775 chars |
| 98 | Typing.com | typing.com | ✅ | 3,915 chars, 1/92 images |
| 99 | Google Earth | earth.google.com/web | ✅ | 356 chars; WebGL canvas, text length not meaningful |
| 100 | NASA Climate Kids | climatekids.nasa.gov | ✅ | → `science.nasa.gov/kids/earth/`; 10,873 chars |

## Retired destinations — replacements measured today

| Retired | Was | Replacement | Result |
|---|---|---|---|
| MetKids | `metkids.metmuseum.org` (DNS gone) | `metmuseum.org/learn/kids-and-families` | ✅ 2,014 chars |
| MetKids (alt) | — | `tate.org.uk/kids` | ✅ 1,744 chars, 2/31 images |
| Youngzine | `youngzine.org` (dead server) | `sciencejournalforkids.org` | ✅ 4,518 chars |
| Wonderopolis | `wonderopolis.org` (closed) | `thekidshouldseethis.com` | ✅ 4,490 chars, 8/39 images |
| National Gallery Kids | `nga.gov/kids` (retired) | `nga.gov/educational-resources` | ✅ 4,860 chars |
| DK Find Out | `dkfindout.com` (closed) | no DK kids site — use Britannica Kids | — |
| Nick Jr | `nickjr.com` (no site) | `nick.com/global` only | 1,062 chars |
| Cartoon Network | `cartoonnetwork.com` (no site) | YouTube channels only | 21/23 images failed |
| Wonderopolis (test) | — | `mysteryscience.com` | ✅ 3,294 chars, free trial wall |

## Caveats

- **Network location:** the audit ran from an Australian connection, so geo-redirects (`au.ixl.com`, `disney.com.au`, `lego.com/en-au`, `weather.com` Perth, `kahoot.com/en-GB`) are expected behaviour, not bugs.
- **Still no interaction:** cookie banners, age gates, logins, video playback and games were not clicked. A page that renders here may behave differently once a consent choice is made — `quizlet.com`, `natgeokids.com` and `cbeebies.com` were measured with their cookie banners still up.
- **The 18 s ceiling:** eight sites (Sheppard Software, Monterey Bay, Science News Explores, LEGO Kids, Minecraft, ReadWorks, Louvre, British Museum) were still fetching assets when measured. They had painted their content, so they count as rendered, but their late images may not have been counted.
- **Not a safety review:** this audit checks rendering only. It does not verify that a site's content, ads or comments are suitable for children.
