# NeuroPal for Android (Flutter)

The phone app in Flutter: Home, Library and reader, Pal, the calming steps and
Settings, in two looks (Classic and Signal). It installs beside the Expo app:
application id `io.neuropal.flutter`, name **NeuroPal F**. How it looks and
behaves: `docs/DESIGN.md`; the reader: `docs/READER-UX.md`; the day on several
devices: `docs/DAY-SYNC.md`.

## Run

Flutter **3.47.7 stable** (Dart 3.13.5), JDK 17, Android SDK 36 with NDK 28.2 and
CMake 3.22.1 (`flutter_secure_storage` compiles a small native library).

```sh
flutter pub get
flutter run        # a connected phone or an emulator
flutter analyze
flutter test
```

An APK for a phone, signed with the test key in the repository (a store version
needs its own):

```sh
flutter build apk --release --target-platform android-arm64
```

Two values can be given to a build with `--dart-define`:

- `NEUROPAL_SERVER=https://…`: the server it starts with. People can choose another
  under Settings → Advanced, or on the sign-in screen.
- `NEUROPAL_TRACE=true`: every message to and from the reading page goes to the
  phone's log. `scripts/android-try.py` reads it on an emulator.

Without a server: "Look around without a server" on the sign-in screen, or
Settings → Advanced → Demo library.

## Where things are

- `lib/main.dart`, `lib/services.dart`, `lib/app.dart`: the start, the long-lived
  parts, and the root (theme, sign-in in front of everything while a server wants it)
- `lib/shell/`: the bar around the pages, the pages' common frame, short notices
- `lib/home/`, `library/`, `pal/`, `calm/`, `settings/`, `auth/`: one folder per page
- `lib/reader/`: the reader. `reader_session.dart` is all of it that isn't drawn;
  `reader_screen.dart` draws the bars around the page
- `lib/ask/`, `lib/study/`: questions about a document, recaps and quizzes
- `lib/data/`: the server, sessions, and what this phone keeps to read offline
- `lib/day/`: check-ins, anchors and tasks, and their sync
- `lib/theme/`: tokens → palette → `NpStyle`, the one source of colours and shapes
- `lib/widgets/`: the parts every page is made of
- `android/…/MainActivity.kt`, `lib/platform/phone.dart`: what only the phone can do

State is provider and ChangeNotifier. Everything that can be pressed goes through
`NpPressable` (name, focus ring, 48 px).

## Made by scripts, never by hand

| Files | Made by |
|---|---|
| `lib/theme/tokens.g.dart`, `test/fixtures/token_cases.json` | `packages/tokens/scripts/sync.js` |
| `assets/reader/`, `lib/reader/core/fold_table.g.dart`, the reader's fixtures | `packages/reader/scripts/sync.js` |
| `lib/pal/crisis.dart`, `test/fixtures/crisis_sentences.json` | `packages/care/scripts/sync.js` |

`lib/reader/core/` is `packages/reader/src` in Dart: every device counts a
document's words the same way, so a place, a highlight and the voice mean the same
word everywhere. If a parity test fails after a sync, fix the Dart, not the fixture.

## Good to know

- **The page is a web view.** `assets/reader/page.html` lays out, turns and
  highlights; the app sends it commands and gets events (listed at the top of
  `packages/reader/page/host.js`). It can't navigate and reads no files. The widget
  that holds it must never be made anew while a document is open: the page would be
  empty until everything is laid out again.
- **The voice** is the phone's own. Engines know no "words per minute":
  `reader/wpm.dart` times what is spoken and remembers each voice's pace. With the
  screen off it reads on through `audio_service`; pictures that only Dart names
  must be in `android/app/src/main/res/raw/keep.xml`, or a release build drops them.
- **A place is never lost.** It is kept on the phone at once, sent soon, and an
  older one never replaces a newer one (`reader/place_keeper.dart`).
- **No answer is not a no.** Only a 401 ends a session; without a connection the app
  opens with what the phone has. One session per server, in the phone's secure
  storage; a token only goes to the server that gave it.
- **Screen readers.** A page that is covered is wrapped in `Hush`: Flutter 3.47
  loses the rest of the semantics tree when something changes in a covered page.
  `test/screens_test.dart` walks what TalkBack finds on every page.
- Plain `http://` is only accepted for machines at home
  (`lib/data/server_address.dart`). Nothing of the app goes into Android's backup.

## Pictures without a phone

`flutter test tool/screenshots_test.dart` draws every page in both looks, light and
dark, on a phone, a tablet, lying down and with 200 % text, to `build/screenshots/`.
