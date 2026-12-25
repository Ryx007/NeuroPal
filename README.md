# NeuroPal

A study and day companion for neurodivergent people. It reads papers and books
aloud with the spoken word marked, answers questions about them from their own
text, and helps with the day: check-ins, anchors, a minimum day, calming
steps, and Pal, a small assistant.

One server, four apps that look and behave alike:

| | Where | Runs on |
|---|---|---|
| **Server** | `neuropal-backend/` | Node, Express, MongoDB, Qdrant, Ollama, Gemini or Claude |
| **Web app** | `neuropal-platform/` | Next.js, a static site; the app is at `/app/` and can be installed |
| **iPhone and iPad** | `neuropal-ios/` | SwiftUI, iOS 18 and later, with widgets |
| **Android** (main) | `neuropal-expo-app/` | Expo SDK 55, React Native |
| **Android** (second) | `neuropal-flutter/` | Flutter; installs beside the first as NeuroPal F |

What they share lives in `packages/` and is copied into each app by a script,
never by hand:

- `packages/reader`: the reading page and the reader's rules
- `packages/tokens`: colours, type, covers, saved looks, Pal's words
- `packages/care`: the crisis check, its answer and the help lines

## Read first

1. `docs/HANDOFF.md`: what is going on now, and the traps
2. `docs/BRAIN.md`: how the whole system works, with every endpoint
3. `docs/READER-UX.md` and `docs/DESIGN.md`: what the apps do and how they look
4. `docs/PROJECT-STATUS.md`, `docs/PLATFORM-PLAN.md`: status and decisions

## Get the apps

Every push is built on GitHub (Actions → the run → Artifacts):

- **Android apps**: both `.apk` files, tried out on an emulator first
- **Native iOS**: an unsigned `.ipa`, and pictures of every screen

The server and the web app run from `deploy/vps/` (Docker Compose behind a
Cloudflare Tunnel): `bootstrap.sh` the first time, `update-web.sh` for a new
web app. Its README has the details.

## Work on it

```bash
# server (needs MongoDB, Qdrant and Ollama; see neuropal-backend/README.md)
cd neuropal-backend && cp .env.example .env && npm ci && npm run dev      # :4000

# a server for trying things: in-memory database, sample library, no AI
node neuropal-platform/scripts/qa/dev-api.cjs 4400 --cors http://localhost:3000

# web app
cd neuropal-platform && npm ci && npm run dev                             # :3000/app/

# Android (main)
cd neuropal-expo-app && npm ci && npx expo start

# Android (second)
cd neuropal-flutter && flutter pub get && flutter run

# iPhone and iPad (on a Mac)
cd neuropal-ios && xcodegen generate && open NeuroPal.xcodeproj
```

Tests: `npm test` in the server, the Expo app and each folder of `packages/`,
`flutter test`, `swift test` in the packages of `neuropal-ios`, and the browser
checks in `packages/reader/e2e` and `neuropal-platform/scripts/qa`. GitHub runs
all of them.

After a change in `packages/<name>`: `node packages/<name>/scripts/sync.js`.
GitHub refuses copies that are out of date.

## Rules that don't change

No ads, no selling of data, no paid placement. The reader, the day tools and
the calming steps stay free. Crisis help is never more than one tap away and
never behind a sign-in. Nobody's documents train a model; the free tier of the
Gemini API doesn't promise that, so a public server needs a paid key (HANDOFF).
