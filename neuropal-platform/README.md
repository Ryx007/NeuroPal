# NeuroPal on the web

The app at `/app/`, and the public pages around it. Next.js (App Router) writes
plain HTML, CSS and JavaScript to `out/`; a small file server sends it. The app
talks to one server only: the NeuroPal backend a person signs in to.

| Address | What it is |
|---|---|
| `/` | The landing page |
| `/learn/`, `/learn/interference/` | Lessons; for now one, with two wave sources to play with |
| `/appearance/` | Make it yours: the look, for everyone, without an account |
| `/privacy/` | What is kept, and where |
| `/sign-in/` | Leads to `/app/`, which asks to sign in by itself |
| `/app/` | Home: how you are, the next anchor, the minimum day, what you were reading |
| `/app/library/`, `/app/read/?doc=…` | The library and the reader |
| `/app/pal/` | What now, Break it down, Brain dump, Sit with me, Talk |
| `/app/settings/` | Settings, one address per topic (`#account`, `#voice`, …) |
| `/app/calm/` | The calming steps; they need neither an account nor a connection |

## Develop

Node.js 22.18 or newer.

```bash
npm install
node scripts/qa/dev-api.cjs 4420 --cors http://localhost:3000 &   # the real backend on a throwaway database
NEXT_PUBLIC_API_BASE_URL=http://127.0.0.1:4420 npm run dev        # http://localhost:3000/app/
```

`scripts/qa/dev-api.cjs` prints the account to sign in with. It has papers, a
700-page document and a book to read, and stands in for the language model.

Four folders are written by scripts from `../packages` and never by hand:
`src/lib/tokens` and `src/styles/tokens.css` (the look, `npm run tokens`),
`src/lib/reader-core` and `public/reader` (the page that the web and the Android
readers share), and `src/lib/neuropal/crisis.ts` (the words that lead to people
instead of a model).

## Build and serve

```bash
NEXT_PUBLIC_API_BASE_URL=https://api.example.com npm run build    # → out/, with its service worker
NP_API_ORIGIN=https://api.example.com npm start                   # http://127.0.0.1:4321
```

`scripts/serve.mjs` is the whole web server. It needs Node.js 22, a folder and
`scripts/csp.mjs` beside it, no packages and no writable disk:
`node serve.mjs <site folder>`. Another static host works too; it then has to
send `Cache-Control: no-cache` for pages, `app/sw.js` and the manifest, and a
long time for `/_next/static/`.

| Variable | For | Effect |
|---|---|---|
| `NEXT_PUBLIC_API_BASE_URL` | the build | The server that Sign in starts with. People can type in another. |
| `NEXT_PUBLIC_BASE_PATH` | the build and `serve.mjs` | The site under a sub-path, such as `/platform` |
| `NP_API_ORIGIN` | `serve.mjs` | The same server, for the content policy |
| `HOST`, `PORT` | `serve.mjs` | Where it listens (default `127.0.0.1:4321`) |

Served over https, the app can only talk to servers with an https address; Sign
in says so. The one exception is a build made for a plain http address.

**The content policy** (`scripts/csp.mjs`) goes out as a header and stands in
every page. A book's own scripts never run and it can't lead anywhere else.

**Without a connection** the app still opens: `scripts/sw.js` keeps its files,
never an answer of the server. Books that were opened, their marks and the place
are kept by the app itself (`src/lib/neuropal/offline.ts`) and synced later. A
new version waits until someone presses Reload.

## Checks

```bash
npm run typecheck
npm run lint
```

With the built site (`npm start`) and a dev API running, `--web`, `--api` and
`--out` say where they are and where pictures go; `--only a,b` runs some parts,
`--browser webkit` or `firefox` another browser. They use `playwright-core`:
once, `npx playwright-core install chromium`.

| Script in `scripts/qa` | Looks at |
|---|---|
| `web-reader.mjs` | The reader: pages, the exact place, marks, the voice, panels, offline, size, speed |
| `web-shell.mjs` | Sign-in, home, Pal, library, settings, accounts, installing, the content policy, every page's fit and accessibility |
| `web-study.mjs` | The study tools |
| `web-day-sync.mjs` | The day on two devices |
| `day-model.mjs`, `web-shell-crisis.mjs`, `markdown-timing.mjs` | Single modules, without a browser |

## What a browser keeps

Everything is per browser and goes when its person signs out, except the look
and the reader's settings.

| Where | What |
|---|---|
| `sessionStorage` `np.session` | The sign-in, until the tab closes. With "Keep me signed in" it is `localStorage` `np.session.kept`. Passwords are never kept. |
| `localStorage` `np.appearance.v1`, `np.app.prefs.v1`, `np.app.reader.v1`, `np.learn.v1` | The look, settings, the reader's page, the lesson's level |
| `localStorage` `np.app.day.v1`, `np.app.palchat.v1`, `np.app.palsit.v1`, `np.app.studydecks.v1` | The day, the chat with Pal, a sitting, flashcards |
| `localStorage` `np.app.place.v1` | The place in the document read last (in `sessionStorage` without "Keep me signed in") |
| IndexedDB `np-offline` | Opened documents, their marks and places, with "Keep me signed in" |
| Cache storage `np-app-…` | The app's own files |
