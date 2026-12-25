# NeuroPal for iPhone and iPad (native SwiftUI)

The native Apple app, built alongside the Expo and Flutter apps while the
cross-platform choice is open. Same server, same sign-in, same look (the
shared tokens in `packages/tokens`).

- **iPhone:** a bar with Home, Library, Pal, Settings and Calm.
- **iPad:** the same bar at the top, or a sidebar where there is room for one beside
  the page. Settings stand beside their list, an open document takes the whole window.
  Each window goes its own way. Keyboard: ⌘1 to ⌘4 the places, ⇧⌘P Pal, ⇧⌘K the
  calming steps (menu "Go").
- **Calming steps:** a window of their own above everything, without a connection or a sign-in.
- **Your day** (check-ins, anchors, minimum day, brain dump) is the same on all your
  devices: `docs/DAY-SYNC.md`. Anchors ring through repeating local notifications.
- **Widgets:** check-in, next anchor, what you are reading, and two for the Lock Screen.

How it should look and behave: `docs/DESIGN.md`.

## Onto your iPhone

| Way | What it needs | It opens for |
|---|---|---|
| `scripts/install-on-device.sh` | A Mac with Xcode and XcodeGen, your Apple ID in Xcode (a free one is enough), the iPhone on its cable with Developer Mode on | 7 days |
| `NeuroPal-unsigned.ipa` from GitHub (Actions, "Native iOS", newest green run) | A program that signs it with your Apple ID, for example Sideloadly or AltStore, on any computer | 7 days |
| TestFlight | The Apple Developer Program, 99 US dollars a year | 90 days per build |

**After 7 days an app signed with a free Apple ID stops opening, the calming steps
too.** What you have in it stays; run the script again and it is all there. Until the app
comes through TestFlight, keep another way to help that doesn't depend on it: 112, and
Telefono Amico 02 2327 2327, in your contacts.

Installed from the `.ipa`, the widgets stay empty: such a program signs the app without
its App Group, where the app and the widgets share the day. Everything else works.

The script explains what is missing, changes nothing in this folder, and installs beside
a released NeuroPal under names of its own: `NP_ID_SUFFIX=.dev` gives the app, the widgets
and their App Group the ids `io.neuropal.ios.dev`, `….dev.widgets` and `group.io.neuropal.ios.dev`.
A free Apple ID allows three such apps on a device and ten new ids in a week.

TestFlight later: join the program, make the app `io.neuropal.ios` in App Store Connect,
open the project in Xcode with your team chosen for both targets, then Product, Archive,
Distribute App, TestFlight. The code stays as it is and `NP_ID_SUFFIX` stays empty. With
a membership, medication anchors can also become Time Sensitive notifications, which get
through a Focus; until then they are ordinary ones.

## Build (a Mac with Xcode 26+)

```sh
brew install xcodegen
cd neuropal-ios
xcodegen generate            # writes NeuroPal.xcodeproj (git-ignored)
open NeuroPal.xcodeproj      # or: scripts/mac-build.sh build iphone|ipad
scripts/mac-build.sh test    # swift test on NeuroPalCore (macOS, no simulator)
scripts/mac-build.sh ui-test iphone   # every screen through the accessibility audit; ipad: also turned
```

The UI tests need Developer Tools access on the Mac (`sudo DevToolsSecurity -enable`),
or the test runner never starts.

No Mac at hand: every push builds, tests and photographs the app on GitHub
(`.github/workflows/ios-native.yml`); the pictures to take are in `scripts/shots.txt`.
On a Mac: `scripts/mac-build.sh shot <name> iphone|ipad -NPMock 1 -NPScreen reader`. All
launch arguments are in `NeuroPal/LaunchOptions.swift`; a Release build ignores them.

The reader's own launch arguments (with `-NPMock 1`): `-NPDoc <id>` with `-NPScreen reader`,
`-NPReaderShow "<steps>"` (what there is stands in `NPReader/Shared/ReaderLaunch.swift`),
`-NPReaderSettings '{"page":"sepia"}'`, `-NPReadAloud 1`, `-NPSearch "<text>"`,
`-NPLibraryView list|grid`, `-NPLibrarySelect 1`. What CI photographs is in `scripts/shots.txt`.

Against a real backend (public mode, invite `np-e2e`, in-memory MongoDB):
`NP_E2E_HOST=http://localhost:4100 scripts/mac-build.sh test` also runs the round trips
in `RealServerTests.swift` and `DaySyncRealServerTests.swift` (`NP_E2E_INVITE` for another code).

The app icon is drawn by `scripts/make-app-icon.sh`.

## Server and session

- The address lives in UserDefaults (`np.apiHost`; default `https://api.ryx007.work`),
  changeable on the sign-in screen ("Server") and in Settings → Advanced. A new
  address is used only after a NeuroPal server answers there (`GET /api/auth/config`,
  else `/api/auth/me`), and saved only once it has. Plain `http://` is accepted only
  on the local network (localhost, private IPv4, link-local, `*.local`, Tailscale
  100.64.0.0/10) — `ServerAddress` in NPCore — and the form says, before it's saved,
  that such a connection isn't encrypted.
- The session is ONE Keychain record `{host, token, user, kind}`
  (`io.neuropal.ios.session`, after-first-unlock, this device only), bound to the
  server origin it came from: a token is never sent to another host, never follows a
  redirect to another origin, and goes over `http://` only to the kind of address it
  was saved for (`StoredSession.kind`: loopback, private network, link-local, `.local`,
  Tailscale). A fresh install starts signed out (Keychain items outlive an uninstall).
- What's left over `http://`: the app can't tell which network it's on, or where a
  local name really points. The same private address on another network (a café's
  192.168.1.x), or a Tailscale address with Tailscale off, gets the token in the clear,
  and anyone on that network can read it. Give the server an `https://` address
  (Tailscale HTTPS, or a reverse proxy with a certificate) to close this.
- Signing out (or the server ending the session) clears what the account left on
  the device: what is being read, Pal's talk, every kept document with its places,
  highlights, cards and cover, uploads on their way, read-aloud; the widgets reload. The day stays: it is the
  person's. It only ever syncs with the account it belongs to; another account that
  signs in starts with a day of its own, and the first one's waits on the device until
  they are back. Deleting the account (Settings → Account) clears the day and the look too.
- The day is in the device's backup, the talk with Pal isn't.
- Boot (`AppSession`): saved session → `/api/auth/me` (200 signed in, a refreshed
  token swapped in; 401 sign-in; no answer → open offline with the cached user).
  No session → 200 is a single-user server; 401 sign-in; no answer opens offline
  unless the user signed out on this device. Only a 401 on a request that carried
  the CURRENT token ends a session (a wrong password never does).

## Layout

| Path | What |
|---|---|
| `project.yml` | XcodeGen spec: the app (iOS 18+, iPhone + iPad), the widget extension, the UI tests |
| `NeuroPal/` | App target: composition root (`AppModel`), the shell (bar, sidebar, Pal's sheet, commands), the calming steps' window, launch options |
| `NeuroPalWidgets/` | WidgetKit extension |
| `NeuroPalUITests/` | On the fixtures: the accessibility audit of every screen, sign-in, the calming steps over anything, what is written and not saved, a turned iPad |
| `Packages/NeuroPalCore` | Platform-neutral, `swift test`-able on macOS |
| ↳ `NPTokens` | Palette + appearance logic ported from `packages/tokens`; `Resources/tokens-data.json` and `Tests/…/Fixtures/cases.json` are GENERATED by `packages/tokens/scripts/sync.js` |
| ↳ `NPCore` | Server models, `NeuroPalAPI` (HTTP + mock), `AppSession` (host-bound session), `KeychainSessionStore`, `ServerAddress`, `AppNavigator`, deep links, `SharedContainer` |
| ↳ `NPReading` | The reader's rules in Swift: words, sentences, equations as text, the place, marks, search, the page's messages, what is kept offline. `Tests/NPReadingTests/Fixtures` is GENERATED from the JavaScript (`packages/reader/scripts/sync.js`) |
| ↳ `NPDay` | The day: check-ins, anchors and their reminders, minimum day, brain dump, day sync, Pal's offline logic (shared with the widgets) |
| `Packages/NeuroPalUI` | SwiftUI: `NPTheme` (the look, buttons, sections, covers), `NPDayViews` (check-in, Pal's suggestion, people to call), `NPAccount`, `NPReader`, `NPHome` (with the calming steps and the widgets' views), `NPPal`, `NPSettings` |

## The reader

- One web view shows the reading page all apps share (`packages/reader/page`, copied to
  `NPReader/Resources/reader`; never edit it here) for text and EPUB alike. It gets chapters
  and commands as JSON and answers with what is on the screen; it may load nothing but a
  book's own pictures, with a pass that is good for that book.
- An open document is a `ReaderSession`, made in `LibraryRootView`. It owns the one place
  (`ReadingPlaceState`): nothing is sent before the server's is known, and a place carries the
  time the person was there, so an older one never replaces a newer one.
- The voice reads the words of the chapter files, not of the web view, which sleeps when the
  phone is locked; the next 25 minutes are always ready.
- The last 20 documents stay on the device (up to 200 MB, plus the ones the person keeps) in
  Application Support, outside backups. Places and highlights made offline are sent later.
- Uploads are the system's (`LibraryUploads.sessionID`): they go on with the phone locked.

## Rules

- The views read shared objects from the environment: `AppSession`,
  `AppNavigator`, `ThemeStore`, `DayStore`, `DaySync` (`@Environment(AppSession.self)`),
  and the resolved look as `@Environment(\.npTheme)`.
- Cross-feature navigation goes through `AppNavigator.open(_:)`; only the
  shell turns it into navigation.
- Colours, fonts and shapes come from `NPTheme` — no literal colours in features.
- Every control: an accessibility label, ≥ 48 pt hit area, Dynamic Type
  (`theme.font(_:size:relativeTo:)`), and no motion when `theme.animates` is false.
- The calming steps never wait for the network or a sign-in.
- Never log tokens, passwords or document text.
