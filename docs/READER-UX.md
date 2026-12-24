# The reader, on every app

One reader, four apps (Expo, Flutter, web, native iOS). It borrows how Google
Play Books *works*: the page comes first, one tap brings the controls, a slider
runs through the whole book. It does not borrow how Play Books *looks*: NeuroPal
keeps its two skins, its own icons and its own words.

- Shared logic: `packages/reader/src` (Dart: `lib/reader/core/reader_core.dart`, Swift: `NPReading`).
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
| tap the middle | opens skim mode | a **Show controls** button for screen readers; Enter |
| tap a word while listening | the voice goes on from there | selection → **Read from here** |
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
← tokens  { chapter, count, words…}  EPUB: the words the voice reads
← page    { chapter, first, last, page, pages, atStart, atEnd, reason }
→ speak   { chapter, word, sentence:[s,e], playing, follow }
→ marks   { items:[{id, chapter, start, end, color, note}] }
← select / mark / tap / corner / leaveSkim / link / jump / key / pinch / haptic / bounds
```

- Words are counted **within the chapter**. Text documents: `position = section.start + word`. EPUB: `packPosition(chapter, word)`.
- A text chapter's blocks: `{kind:"heading"|"text", text}`; with equations `{kind:"text", parts:["words", {tex, show}, …]}`; a display equation `{kind:"math", tex, show}`. One equation is one word, exactly like the word streams the apps already have. `heading` is a title that is not part of the words.
- Long parts make fewer half-empty pages: text documents without real chapters are cut into parts of about 120 paragraphs (at most 12 000 words), not 40.
- `needMath`: answer with `mathKit` (phone apps: `{script, css}` from the bundled `math.js`, `math.css`; web: load `/reader/math.js`, pass `renderMath`).
- Fonts: `fontCss` is the text of `font-<id>.css`; families are `NP Atkinson`, `NP Inter`, `NP Lora`, `NP Mono`, `NP OpenDyslexic`. `skin` maps to the skin's body face (Signal: Atkinson; Classic: Inter). `book` sends no `fontFamily`.
- Phone apps load `page.html` in one web view: no zoom, no bounce, no navigation away (every link arrives as an event), no file or storage access, inspection off in release builds. Send commands with `npReceive(json)`; read events from the bridge. On `hello` (also after the web view's process was killed) send `style`, then `open` at the current place.
- The app keeps the words itself for reading aloud with the screen off; it only tells the page where the voice is.

## 6. Data

**Positions** are saved after 1.5 s of quiet and on leaving: `PATCH /documents/:id/progress {progress, lastWordIndex, lastPage, at}` where `at` is when the person was there. The newer place wins (`newerPlace`), on the server too.

**Bookmarks, highlights, notes** live on the device first and sync in the background:
`POST /documents/:id/annotations/sync {items}` sends everything changed since the last answer (deletions as tombstones) and gets the whole merged list back.
Ids are made on the device (UUID). Merging is by id, newest `updatedAt` wins, a deletion wins a tie (`mergeAnnotations`). Highlights never overlap: a new one over old ones joins them and keeps their notes (`addHighlight`). When a document was processed again, `reanchor` finds the words' new place.

**Offline copies.** Opening a document saves its text (or EPUB chapters) on the device: the last 20 documents, up to 200 MB, oldest first out. Never on a shared browser when the person says so (Settings → Keep documents on this device).

**Covers**: `GET /documents/:id/cover?w=320` (JPEG, or 404 → the app draws a typographic cover from the title in the skin's colours).
**Recap**: `POST /documents/:id/recap {chapter, word}`. **EPUB search**: `GET /documents/:id/epub-search?q=`.

## 7. Speed

- A saved document shows its first page in under 500 ms; one from the server shows the page colour at once and text as soon as the first chapter arrives.
- A page turn never waits for the network: the chapter before and after are ready.
- A spoken word never lays the page out again and never re-renders a list.
- At most three chapters exist at a time.

## 8. The library

Continue reading (cover, title, chapter, `35 min left`) · a grid of covers with a progress line, or a list · sort (last read, added, title, author) and filter (all, unread, reading, finished; PDF, EPUB, notes) · search · select several to delete or sort into shelves. Two columns on a phone, more as the window grows; never a stretched phone layout on a tablet.
