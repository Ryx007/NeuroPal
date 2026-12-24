# How NeuroPal looks and behaves, on every app

For someone whose attention is already full. The rule behind all others:
**quiet until you need it.** Two skins stay as they are in character: Signal
(a piece of lab equipment: flat panels, wide Archivo headings, Atkinson text)
and Classic (soft glass, Space Grotesk and Inter). This page says how to use
them. The reader has its own page: `docs/READER-UX.md`.

## Eight rules

1. **One loud thing per screen.** The full accent (`accentFill`) is for the one
   thing to do next. What is chosen (tab, filter, menu row) gets the tint
   `selected` + `selectedInk`. No second filled button beside the first.
2. **Titles are words, not labels.** Sentence case in the skin's `displaySemi`
   face. No tracked capitals, no small label above a title, no codes (`CH-01`),
   no `A · B` strings. The mono face only for numbers that run (a timer).
3. **A box is a thing you can pick up**: a book, an anchor, Pal's suggestion.
   Sections of a page aren't boxed; space (32) separates them, hairlines
   separate rows. Never a box in a box. At most one raised panel per screen
   (Signal: its border and offset shadow; Classic: its glass).
4. **Everything once.** One control for one thing, one way to say it.
5. **Show, don't explain.** No sentence under a page title saying what the page
   is. An empty screen says what to do, with one button.
6. **Motion answers a touch** (120–220 ms, ease-out). Nothing moves by itself but
   the skin's field on Home, and that rests when the person is overwhelmed or
   motion is off.
7. **Nothing behind text**: no grid, grain or glow under words.
8. **The way out is always in the same place**: Calm is the last item of the bar
   or rail on every screen; in the reader it is in More, and the `C` key.

## Measures

Space: 4 8 12 16 24 32 48. Page edge 20 on a phone, 32 from 700 px. Page title 28/34
(34/40 from 1024), section title 19/26, body 16/24, second line 14/20, nothing
under 13. Targets ≥ 48. Everything holds at 200 % text: wrap, never cut.
Contrast AA everywhere; state is never colour alone (shape, word or tick too).

Widths, by the window (the reader: by its own width): **< 700** phone, one column,
bottom bar · **700–1099** tablet, 80 px rail with words under the icons, two columns
where there is something for both · **≥ 1100** desktop, 224 px sidebar, content up to
1200 centred in what is left. A phone lying down (height < 480): bars slim, no big titles.

**Bar, rail, sidebar**: Home, Library, Pal, Settings, Calm. Chosen: icon and word in
`selectedInk` on a `selected` pill, not a block of accent. Calm: a leaf in `calm`.
Keyboard hints only in the `?` dialog and in tooltips.

**Sheets**: from below on a phone (a grip, a title, Close), a dialog or side panel from
700. Closing by a tap outside only when the press began there, and never when
something typed would be lost: ask.

**Undo, not "are you sure"**: deleting shows Undo for 6 seconds. Only what can't come
back (a document, the account) asks first.

**Waiting**: what is known at once, grey shapes after 140 ms, a word after 2 s, a way
out after 10 s. **Errors** say what happened and what to do, in one sentence.

## Covers

`GET /documents/:id/cover` where `hasCover`; else `coverFor(title)` (tokens): the title in
`displaySemi` and the author on a coloured jacket under an interference pattern. 2:3,
radius 6, a hairline edge in light looks. The same document has the same cover everywhere.

## Screens

**Home** keeps the person's own order and sizes of tiles; tiles are sections now, not boxes.
- `Good evening, Ryx` and the date in words. Nothing under it.
- *Check-in*: `How are you right now?` One control: the slider, with its three words below it as
  buttons (Okay, A bit off, Overwhelmed; shape + colour + word). The knob and the three rows go.
  After a check-in it folds to one line: `Okay since 14:20` + Change. Overwhelmed offers **Open the
  calming steps** at once and quiets the rest of the page.
- *Next anchor*, or Pal's suggestion when there is none: the raised panel, with the page's one accent button.
- *Continue reading*: cover, title, chapter, `35 min left`, a round Listen button; the row opens the book.
- *Minimum day*: `1 of 3 done`, rows with a tick (48 px) and hairlines, Edit as plain text.
- Wide: two columns, filled in the person's order: large tiles left, medium and small right.

**Library**: title, search, Add. A row: filter, sort, covers or list. *Continue reading*: one wide card
(cover, title, author, chapter, time left, Read, Listen). Then covers: 2 across on a phone, as many as fit at
150–190 px on wider screens: cover, two lines of title, author, a thin progress line, a tick when finished.
Preparing: the cover dimmed, `Preparing 62 %`. Failed: the reason in words and Try again. `⋯` and press-and-hold:
Open, Listen, Ask about it, Details, Rename, Mark as finished, Keep on this device, Delete. Several at once: Select.
A list view for people who prefer rows.

**Pal**: his face (56) beside what he says, then the five tools as one row of words. *What now?* gives one suggestion
in the raised panel: Do it, Something else. Talk is a plain conversation.

**Calm**: takes the whole screen: no bar, no pattern, no red. `calm` is its only colour. One step at a time in large
type (22/32), four dots, Back and Next at the bottom, **Talk to someone** always at the top with the numbers one tap
away. Works without a connection, over anything else that is open, at any text size, and never needs a sign-in.

**Settings**: a list of topics with the current value at the right (`Look: Signal, Graphite`); each opens its page, or its panel
on wide screens. Looks are small live previews to tap; colours are named swatches. Rare things (server address, saved copies) under Advanced.

**Sign-in**: one column, 400 wide. An eye button inside the password field. The server as one line, `Server: api.ryx007.work` + Change,
filled in from the build. What went wrong is written under the field it belongs to.
