# NeuroPal for Android (Expo)

The phone app: Home, Library and reader, Pal, notes, the visualizer, the calming
steps. Expo SDK 55, React Native 0.83 (New Architecture), plain JavaScript,
Redux Toolkit, React Navigation. How it looks and behaves: `docs/DESIGN.md`; the
reader: `docs/READER-UX.md`; the day on several devices: `docs/DAY-SYNC.md`.

## Run

```bash
npm ci
cp .env.example .env      # the server's address
npx expo start            # needs a development build on the phone
npm run web               # or in a browser, without alarms and widgets
npm test                  # the logic, with stand-ins for the phone and the server
```

The APK is built with Gradle from `npx expo prebuild -p android`. Two things are
only in a native build: `modules/np-alarms` (alarms to the minute) and
`plugins/with-storage-room.js` (more room in the phone's key-value store).

## Where things are

- `App.js`, `src/providers/AppProviders.jsx`: fonts, theme, the start-up
- `src/navigation/`: the pages and the bar around them
- `src/screens/`: one file per page
- `src/components/primitives.jsx`, `Screen.jsx`, `Sheet.jsx`, `toast.js`: the one
  set of parts that every page is made of
- `src/store/`: the state. `persist.js` keeps it on the phone, apart for each
  account; `ApiLink.js` knows where the server is and who is signed in there
- `src/services/`: the rest that isn't a screen. `session.js` (who is here),
  `alarms.js` + `alarmPlan.js`, `notesSync.js`, `daySync.js`, `fileStore.js`
- `src/widgets/`: the home-screen widget
- `scripts/*.test.mjs`: the tests; `scripts/stubs.mjs` stands in for the phone

Files that say GENERATED come from `packages/`: change them there and run the
sync script named at their top.

## Rules

- What a person makes is kept on the phone first; the server follows. Nothing
  waits for a connection, and a failed save is tried again until it arrives.
- Anything typed that could go to an AI passes `services/crisis.js` first.
- Every page works at 200 % text, with a screen reader, without motion.
