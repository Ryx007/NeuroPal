# The reader, on every app

One reader, four apps (Expo, Flutter, web, native iOS). It borrows how Google
Play Books *works*: the page comes first, one tap brings the controls, a slider
runs through the whole book. It does not borrow how Play Books *looks*: NeuroPal
keeps its two skins, its own icons and its own words.

- Shared logic: `packages/reader/src`: `index.js` (positions, pages, time left, search, marks, settings), `text.js` (a text
  document's words, sentences, chapters and parts, its language), `place.js` (where the person is, and who gets told). Dart: `lib/reader/core/`, Swift: `NPReading`.
- Shared reading page: `packages/reader/page`. It draws the text, turns pages, selects, highlights.
  The apps draw everything around it: bars, sheets, voice, storage, sync.
- Never edit a generated copy. Change `packages/reader`, then `node packages/reader/scripts/sync.js`.

## 1. The screen

**Reading** (the default). Only the page, plus:

| Where | What |
|---|---|
| bottom left, one quiet line | the status: `Page 12 of 210`. A tap goes to the next mode: `5 min left in chapter` → `1 h 5 min left in book` → `6%` → nothing (an empty 48 px target stays) → back. Remembered. |
| bottom right, always there | **Listen**: round, 48 px or more. While speaking it is Pause. |
| top right corner of the page | the bookmark ribbon, when this page has one |

| Gesture | Does | Same thing without the gesture |
|---|---|---|
| tap the left or right 22 % | previous / next page | arrow buttons when a screen reader or keyboard is in use; ← → keys |
| swipe | the page follows the finger | the same |
| tap the middle | opens skim mode, also while listening | a **Show controls** button for screen readers; Enter |
| tap a word twice while listening (a mouse: click it) | the voice goes on from there | selection → **Read from here** |
| tap the top right corner | bookmark on / off | the bookmark button in skim mode; `B` |
| press and hold a word | selects it (then drag the handles) | keyboard selection on the web |
| pinch | type size | Display options |

**Skim mode** (controls). The page shrinks to a card with its neighbours at the
sides; the desk colour shows around it.

- Top bar: Back · title (one line, ellipsis) · Search · Display options (`Aa`) · Bookmark · More.
- More: Catch me up · Ask about this document · Study · Original pages (PDF only) · Go to page… · About this document.
- Bottom panel: chapter title and `12 of 210`; a slider over the whole document with a bubble
  (chapter, page) while dragging; Contents button; Listen button.
- After a jump of more than one page (slider, contents, search, link): a marker stays on the slider and a
  chip **Back to page 12** for as long as the reader is open or until used.
- A tap on the card, Back, or Esc returns to reading. Swiping the card turns pages.
- On wide screens (≥ 1024 px, a pointer) the bars simply stay visible in a slim form and the page is not shrunk;
  `F` hides them.

**Contents** (sheet; a side panel from 840 px). Tabs: **Chapters** · **Bookmarks** · **Notes**.
- Chapters: nested, page number at the right, the current one marked and scrolled to, read ones ticked.
- Bookmarks: page and the first words. Notes: colour (with its name for screen readers), the quoted words, the
  note, the page; filter by colour; **Export** as Markdown (`annotationsMarkdown`).
- Deleting shows **Undo** for 6 seconds.

**Selection bar** (above the selection, or below when there is no room): four colours, Note, Ask, Copy, More
(Read from here, Search in this document, Share/Look up where the system has it). Colours are named, never
colour alone. Tapping an existing highlight opens the same bar with its colour ticked, its note, and Remove.

**Display options** (sheet, page visible behind it so changes show at once). Tabs:
- **Text**: size (− / value / +, and a slider), font (each in its own face), line spacing, letter spacing, align (left, justified), margins, layout (Auto, One page, Two pages, Scroll).
- **Light**: brightness (phone apps), page colour (five swatches with names), Night warmth (Off, In the evening, Always).
- **Focus**: highlight while listening (Word, Sentence, Both, None), reading ruler, turn pages with the voice, page animation (Slide, Fade, None), what the status line shows, volume keys turn pages (Android).
- **Reset** at the end, with Undo.

**Listening.** Listen starts at the first word on the page (or the selected word, or where the voice was, if that is on this page).
One slim bar at the bottom: play/pause, back and forward a sentence, speed (WPM), sleep timer, more (voice, pitch, close).
Voice options say it in one line: "Tap a word twice to hear it from there."
The page is laid out *above* the bar (`insets.bottom`): text is never covered. The page turns with the voice. If the person turns away,
the voice goes on and a chip **Back to the voice** appears. Sleep timer: 5, 10, 15, 25 minutes, end of chapter.

**Original pages ⇄ Flowing text** (PDF, arXiv). Original pages are images of the pages, paged, with pinch and double-tap zoom.
Reading aloud works in flowing text only; pressing Listen there switches over at the same page and says so.

**Catch me up.** After 20 hours away and between 5 % and 98 % (`offerRecap`), a chip on opening: **Catch me up**.
One tap asks the server for a recap of what comes *before* this page only (never after: no spoilers). Never automatic, because it costs
an AI request. Offline: the last sentences before this place and the latest highlights.

**Search in this document.** Accents and punctuation don't matter (`searchWords`). Results: chapter, page, the words around the hit in bold.
Choosing one goes there and flashes it; **Back to page …** returns. The search and its place in the list are kept while the reader is open.

**Go to page.** Type a page as printed ("xiv" works). An unknown page says `This document has pages 1–210.`

## 2. Page numbers

Printed page numbers when the document has them (PDF, EPUB page lists), else one page per 250 words. They never change with type size or
device (`buildPages`). Several screens can belong to one page. Say *page* only for these; the word *screen* never appears in the app.

## 3. States

| State | Shows |
|---|---|
| opening | the page colour at once; grey lines after 140 ms; never a spinner on white |
| cached | the saved copy at once, at the saved place; the server's place wins if newer, with the chip **Back to page …** for the old one |
| offline, not saved | `This document isn’t on this device yet. Connect once to open it.` + Try again |
| still being prepared | what is ready, plus a line `Preparing: 60 %` ; the reader opens as soon as there is text |
| failed to process | the server's reason in one sentence + **Process again** |
| signed out / server gone | the saved copy still opens; Ask, Study and Catch me up explain what they need |
| end of the document | a quiet last page: `You finished “Title”.` with Study, Read again, Back to the library |

## 4. Accessibility (WCAG 2.2 AA, and past it)

- Screen reader on: controls always visible, tap zones off, layout **Scroll** unless the person chose otherwise, so reading runs on without stopping at each page (Play Books stops). Page changes are announced politely, once: `Page 13`.
- Every gesture has a button. Targets ≥ 48 px. Focus visible, never trapped, returned where it came from.
- 200 % text: bars wrap or scroll, nothing is cut. Landscape and split screen work.
- Reduced motion (system or app): page animation None, no sliding bars.
- Page colours hold ≥ 7:1 for text, highlights ≥ 4.5:1, warm or not (tested).
- The status line and slider have text values: `Page 12 of 210, chapter 2: Correlation functions`.
- Keys (web; also a hardware keyboard on the phones): ← → PageUp PageDown turn · Shift+← → sentence · Shift+↑ ↓ paragraph · Space play/pause · Home End first/last page · `B` bookmark · `/` search · `T` contents · `D` display options · `S` study · `F` bars · `R` ruler (↑ ↓ move it) · Esc closes. Off when single-key shortcuts are off.

## 5. The page: how an app uses it

`packages/reader/page/host.js` lists every command and event. In short:

```
→ style   { settings, look: {colours:{background,text,dim,link,accent,accentInk,desk}, dark, warmth, fontFamily, reduceMotion}, fontCss, insets:{top,bottom} }
→ open    { chapters: n, at: {chapter, word} }
← need    { chapter }            → chapter { index, kind:"epub", xhtml, base, anchors, title }
                                 → chapter { index, kind:"text", title, heading, blocks }
← tokens  { chapter, count, words, kinds, pids, glue }   EPUB: the words the voice reads
← quiet   { chapter, ranges }        EPUB: words that count but aren't spoken (hidden text, note numbers)
← page    { chapter, first, last, page, pages, atStart, atEnd, reason }
→ speak   { chapter, word, sentence:[s,e], playing, follow }
→ marks   { items:[{id, chapter, start, end, color, note}] }
← select / mark / tap / corner / leaveSkim / link / jump / key / pinch / haptic / bounds
```

- Words are counted **within the chapter**. EPUB: `packPosition(chapter, word)`; the page's chapter is the spine index.
- Text documents: `shapeText(answer of /text)` gives `words`, `speech`, `ends` (sentences), `chapters` (for the contents, the
  title in the bars and the time left; empty when there are none), `parts` (what the page calls a chapter), `anchors` (printed
  pages for `buildPages`). For the page: `open {chapters: doc.parts.length}`, on `need {chapter: i}` answer
  `{index: i, kind: "text", title, lang, blocks: partBlocks(doc, i)}`. `position = doc.parts[i].start + word`, back with `partAt`.
  The timeline is `buildTimeline({kind: "text", chapters: chapterLengths(doc)})`.
- One equation is one word, in both kinds. The voice says "equation" for it, nothing, or a reading of the TeX (`equations`), as set.
- EPUB speech: leave out `quiet` words and pictures; join `glue` words to the one before ("un" + "likely"). A chapter without
  words (a drawn cover, a blank page) doesn't stop the voice: it goes on to the next one.
- The voice speaks the document's language: the book's own (`meta.language`), else `detectLanguage(words)`; never the phone's.
- With no chapters, Contents says `This document has no chapters.` and the status line skips "left in chapter".
- `needMath`: answer with `mathKit` (phone apps: `{script, css}` from the bundled `math.js`, `math.css`; web: load `/reader/math.js`, pass `renderMath`).
- Fonts: `fontCss` is the text of `font-<id>.css`; families are `NP Atkinson`, `NP Inter`, `NP Lora`, `NP Mono`, `NP OpenDyslexic`. `skin` maps to the skin's body face (Signal: Atkinson; Classic: Inter). `book` sends no `fontFamily`.
- Phone apps load `page.html` in one web view: no zoom, no bounce, no navigation away (every link arrives as an event), no file or storage access, inspection off in release builds. Send commands with `npReceive(json)`; read events from the bridge. On `hello` (also after the web view's process was killed) send `style`, then `open` at the current place.
- The app keeps the words itself for reading aloud with the screen off; it only tells the page where the voice is.

## 6. Data

**The place.** One object owns it: `src/place.js` (`openPlace`, `placeKnown`, `placeMoved`, `placeToSend`, `placeSent`; Dart and Swift
ports beside the others). Don't keep a second copy anywhere. Its rules, each of which was a bug in an app:
- It is what is on the screen (the page's `first` word), or the voice's word while listening. Reading by eye counts.
- `known` is false until the server or this device has said where the person was. **Nothing is sent while it is unknown** and nobody
  has moved; a failed request is tried again, and is not "start at 0".
- Only a move by the person or the voice in this app is sent, never the place just loaded, and never because the app went to the background.
- On coming back to the front, ask again: a newer place from another device wins, with the chip **Back to page …** for the old one.
- Saved on the device at once, on the server after 1.5 s of quiet and on leaving; without a connection, when it is back.
- `heard` is the stamp of the server's place this device last heard of; it is kept with the place, and so is whether the server ever got
  it (`unsent`). When the place here is the newer one but the server's is one this device never heard of, the person read on elsewhere
  meanwhile: this place stays, and that one is a tap away (**Back to page …**; not when it is on the same page or the next).
- Nothing is sent before the server has said what it knows, also after a send that failed: ask again first.
- A place whose document is closed goes when there is a connection. The app asks for the server's first: when `placeMayGo` says no
  (read elsewhere, unseen here) it waits until the document is opened. A document the server doesn't know (404) is forgotten; one the
  server refuses doesn't hold up the others; no connection or an ended session stops the round.

`GET /documents/:id/progress` → `{progress, lastWordIndex, lastPage, timeSpentSec, positionAt, lastOpenedAt, completedAt}`
`PATCH /documents/:id/progress {progress, lastWordIndex, lastPage, timeSpentSec, at}` → the stored session. `at` is when the person was
there; an older one never replaces a newer one (the time spent still counts), so use the answer. `timeSpentSec` = seconds since the last
call. Text: `lastWordIndex` = position, `lastPage` = printed page. EPUB: `lastWordIndex` = word in the chapter, `lastPage` = chapter (from 0).
Send `progress: 1` when the last word was reached.

**Bookmarks, highlights, notes** live on the device first and sync in the background:
`POST /documents/:id/annotations/sync {items}` (at most 500 a time) sends what changed since the last answer, deletions as tombstones,
and returns the whole list: `{items, now}`. One item: `{id, kind: "highlight"|"bookmark", wordStart, wordEnd, color, excerpt, note, page,
createdAt, updatedAt, deletedAt}`, stamps like `2026-12-24T21:00:00.000Z`. Ids are made on the device (UUID). Merging is by id, the
newest `updatedAt` wins, a deletion wins a tie (`mergeAnnotations`); merge the answer with the list on the device, don't replace it.
Highlights never overlap: a new one over old ones joins them and keeps their notes (`addHighlight`). When a document was processed again,
`reanchor` finds the words' new place. A note is saved while it is being written (every 0.8 s, and when the app or tab goes away).

**The document.** `GET /documents` → a list without contents or page maps: `{_id, title, subtitle, type, status, progress (of preparing),
ingestStage, ingestError, pageCount, wordCount, meta: {authors}, readingProgress, lastReadAt, finishedAt, hasCover, ingestFinishedAt, createdAt}`.
`GET /documents/:id/text` → `{text, title, toc, pageMap, pageCount}`; 409 `{error, status, progress}` while it is prepared. Keep the saved
text by id **and** `ingestFinishedAt` (an edited note has new text under the same id).
`GET /documents/:id/epub-manifest` → `{spine: [{href, title, words}], totalWords, toc: [{title, href, chapter, word, children}], pageList:
[{page, href, chapter, word}], cover, meta: {title, authors, language}}`. Chapters come from `/documents/:id/epub/t/<ticket>/<href>`
(`GET /documents/:id/ticket` → `{ticket, expiresAt}`; `null` on a server without sign-in, then `/epub/<href>`); `base` for the page is that URL’s folder.
`GET /documents/:id/page/:n` (JPEG, 503 = busy, ask again) · `GET /documents/:id/cover?w=320` (JPEG or the book's picture, 404 → the app draws
a typographic cover from the title in the skin's colours). Both take the header or `?t=<ticket>`.
`GET /documents/:id/epub-search?q=` → `{q, hits: [{chapter, start, end, before, match, after}], more}`. Text documents are searched on the device.
`POST /documents/:id/recap {chapter, word}` → `{where, points: [], terms: [{term, meaning}]}`; 422 when there is too little before the place.

**Offline copies.** Opening a document saves its text (or EPUB chapters) on the device: the last 20 documents, up to 200 MB, oldest first out. Never on a shared browser when the person says so (Settings → Keep documents on this device).

**Whose they are.** What is kept belongs to one account of one server; another one never sees it, and it is never sent for another.
Signing out or deleting the account removes all of it. When the *server* ends the session (it ran out, the password was changed
elsewhere), what the server has too goes (texts, covers, the library list); what may exist only here waits unseen for the same account:
places and marks, flashcards, the talk with Pal. In a browser without "Keep me signed in" everything lives in the tab and goes with it,
after an attempt to send it; signing out sends first, and asks before something unsent is lost.

## 7. Speed

- A saved document shows its first page in under 500 ms; one from the server shows the page colour at once and text as soon as the first chapter arrives.
- A page turn never waits for the network: the chapter before and after are ready.
- A spoken word never lays the page out again and never re-renders a list.
- At most three chapters exist at a time. Nothing else on the screen re-renders for a word.
- The library list is asked for again only while something is being prepared and the library is in view, and the next request waits for the last.

## 8. The library

Continue reading (cover, title, chapter, `35 min left`) · a grid of covers with a progress line, or a list · sort (last read, added, title, author) and filter (all, unread, reading, finished; PDF, EPUB, notes) · search · select several to delete or sort into shelves. Two columns on a phone, more as the window grows; never a stretched phone layout on a tablet.
