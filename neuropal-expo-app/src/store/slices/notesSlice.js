import { createSlice, nanoid } from "@reduxjs/toolkit";

// Handwritten and typed notes. The phone's copy comes first: a note is made,
// written and deleted here at once, and services/notesSync.js carries it to the
// server. A note stays `dirty` until its own save is confirmed, and nothing the
// server lists ever replaces a dirty note.
//
//   { id, _id, kind, title, blocks, strokes, contentMarkdown, documentId,
//     anchor, createdAt, updatedAt,
//     dirty, rev,     // rev counts the edits made here
//     serverAt,       // the server's stamp of the version this one builds on
//     sentKey,        // what went out in a save whose answer never came
//     unsure,         // from version 4, which kept no record of failed saves
//     problem }       // the server refused it: "too-big" | "refused"
//
// `id` never changes; `_id` is the server's and arrives with the first save. The
// server keeps the `id` of a note made here as `clientId`: a first save that goes
// out twice makes one note.
// `gone` lists deletions the server hasn't confirmed: [{ _id, at }].

const now = () => new Date().toISOString();

// What a save carries, title as the server keeps it.
export function noteContent(n) {
  return {
    kind: n.kind,
    title: String(n.title || "").trim().slice(0, 200) || "Untitled note",
    contentMarkdown: n.contentMarkdown || "",
    strokes: n.strokes || [],
    blocks: n.blocks || [],
    documentId: n.documentId ? String(n.documentId) : null,
  };
}

// A short name for that content (FNV-1a), to recognise our own version when the
// server lists it.
export function contentKey(n) {
  const text = JSON.stringify(noteContent(n));
  let h = 0x811c9dc5;
  for (let i = 0; i < text.length; i += 1) h = Math.imul(h ^ text.charCodeAt(i), 0x01000193) >>> 0;
  return `${text.length}-${h.toString(36)}`;
}

const fromServer = (n) => ({
  id: String(n._id),
  _id: String(n._id),
  kind: n.kind,
  title: n.title || "",
  contentMarkdown: n.contentMarkdown || "",
  strokes: n.strokes || [],
  blocks: n.blocks || [],
  documentId: n.documentId || null,
  anchor: n.anchor || null,
  createdAt: n.createdAt || n.updatedAt,
  updatedAt: n.updatedAt,
  serverAt: n.updatedAt,
  dirty: false,
  rev: 0,
});

const newestFirst = (a, b) => (a.updatedAt < b.updatedAt ? 1 : a.updatedAt > b.updatedAt ? -1 : 0);

const initialState = {
  items: [],
  gone: [],
  // When each note's last save was confirmed (notesSync's own count, this run only).
  confirmed: {},
  ready: false, // the phone's own copies are read
  error: null, // why the server's list didn't come
};

const notesSlice = createSlice({
  name: "notes",
  initialState,
  reducers: {
    hydrateNotes(state, action) {
      const { items = [], gone = [] } = action.payload || {};
      const read = new Set(items.map((n) => n.id));
      // Notes made while the files were still being read stay.
      state.items = [...items, ...state.items.filter((n) => !read.has(n.id))].sort(newestFirst);
      state.gone = [...gone, ...state.gone];
      state.ready = true;
    },

    // ---- made here ----
    addNote: {
      reducer(state, action) {
        state.items.unshift(action.payload);
      },
      prepare({ title = "", blocks = [], strokes = [], documentId = null, anchor = null } = {}) {
        const at = now();
        const id = `n-${Date.now().toString(36)}-${nanoid(8)}`;
        return {
          payload: { id, _id: null, kind: "canvas", title, blocks, strokes, contentMarkdown: "", documentId, anchor, createdAt: at, updatedAt: at, serverAt: null, dirty: true, rev: 1 },
        };
      },
    },
    // Every finished stroke, every letter: the store first; the file and the
    // server follow on their own time.
    saveNote(state, action) {
      const { id, blocks, strokes, title } = action.payload;
      const note = state.items.find((n) => n.id === id);
      if (!note) return;
      if (blocks) note.blocks = blocks;
      if (strokes) note.strokes = strokes;
      if (title !== undefined) note.title = title;
      if (note.kind !== "canvas") {
        // An older typed note: its text is the canvas's first box now.
        note.kind = "canvas";
        note.contentMarkdown = "";
      }
      note.updatedAt = now();
      note.dirty = true;
      note.rev = (note.rev || 0) + 1;
      delete note.problem;
      delete note.unsure;
    },
    removeNote(state, action) {
      const note = state.items.find((n) => n.id === action.payload);
      if (!note) return;
      state.items = state.items.filter((n) => n.id !== note.id);
      if (note._id) state.gone.push({ _id: note._id, at: Date.now() });
    },
    // Undo. When the deletion has already reached the server, the note goes
    // there again as a new one.
    restoreNote(state, action) {
      const note = action.payload;
      if (!note || state.items.some((n) => n.id === note.id)) return;
      const waiting = state.gone.some((g) => g._id === note._id);
      state.gone = state.gone.filter((g) => g._id !== note._id);
      const again = note._id && !waiting;
      state.items.push(again ? { ...note, _id: null, serverAt: null, dirty: true, rev: (note.rev || 0) + 1 } : note);
      state.items.sort(newestFirst);
    },

    // ---- what the server said (services/notesSync.js) ----
    noteSaved(state, action) {
      const { id, rev, server, order } = action.payload;
      const note = state.items.find((n) => n.id === id);
      if (!note) {
        // Deleted here while its first save was out: the server has it now.
        state.gone.push({ _id: String(server._id), at: 0 });
        return;
      }
      note._id = String(server._id);
      note.serverAt = server.updatedAt;
      if (note.rev === rev) note.dirty = false;
      delete note.sentKey;
      state.confirmed[id] = order;
    },
    // It went out, no answer came: it may have arrived.
    noteUnanswered(state, action) {
      const note = state.items.find((n) => n.id === action.payload.id);
      if (note) note.sentKey = action.payload.key;
    },
    noteRefused(state, action) {
      const { id, rev, problem } = action.payload;
      const note = state.items.find((n) => n.id === id);
      if (note && note.rev === rev) note.problem = problem;
    },
    // Deleted on another device, but edited here since: it goes on as a new note.
    noteUnknownThere(state, action) {
      const note = state.items.find((n) => n.id === action.payload);
      if (note) Object.assign(note, { _id: null, serverAt: null, dirty: true });
    },
    noteDeleted(state, action) {
      state.gone = state.gone.filter((g) => g._id !== action.payload);
    },
    // The same person on another server: every note is new there.
    notesMoveOn(state) {
      state.gone = [];
      state.confirmed = {};
      for (const note of state.items) {
        Object.assign(note, { _id: null, serverAt: null, dirty: true, rev: (note.rev || 0) + 1 });
        delete note.unsure;
        delete note.sentKey;
      }
    },
    // The server's whole list. `order`: the count when it was asked for; a save
    // confirmed after that is newer than the list, whatever the list says.
    adoptNotes(state, action) {
      const { list, order } = action.payload;
      state.error = null;
      const deleted = new Set(state.gone.map((g) => g._id));
      const byServerId = new Map(state.items.filter((n) => n._id).map((n) => [n._id, n]));
      const unanswered = state.items.filter((n) => !n._id && n.sentKey);
      const settled = (n) => (state.confirmed[n.id] || 0) > order;
      const listed = new Set();
      const next = [];
      for (const raw of list) {
        if (!raw || !raw._id || deleted.has(String(raw._id))) continue;
        const theirs = fromServer(raw);
        let mine = byServerId.get(theirs._id);
        const ours = !mine && raw.clientId && state.items.find((n) => !n._id && n.id === raw.clientId);
        if (ours) {
          // Our own first save: the app was closed before its answer was written down.
          Object.assign(ours, { _id: theirs._id, serverAt: theirs.updatedAt, dirty: contentKey(theirs) !== contentKey(ours) });
          delete ours.sentKey;
          listed.add(ours.id);
          next.push(ours);
          continue;
        }
        if (!mine && unanswered.length) {
          // Our own first save, whose answer was lost.
          const key = contentKey(theirs);
          mine = unanswered.find((n) => n.sentKey === key && !listed.has(n.id));
          if (mine) mine._id = theirs._id;
        }
        if (!mine) {
          next.push(theirs);
          continue;
        }
        listed.add(mine.id);
        next.push(mine);
        if (settled(mine) || mine.serverAt === theirs.updatedAt) continue;
        if (mine.unsure) {
          // Version 4 took the server's stamp with every save that arrived, so a
          // later stamp with other content is an edit that didn't.
          delete mine.unsure;
          mine.serverAt = theirs.updatedAt;
          if (mine.updatedAt > theirs.updatedAt && contentKey(mine) !== contentKey(theirs)) Object.assign(mine, { dirty: true, rev: 1 });
          else Object.assign(mine, { ...theirs, id: mine.id });
          continue;
        }
        if (!mine.dirty) {
          Object.assign(mine, { ...theirs, id: mine.id });
          continue;
        }
        const theirKey = contentKey(theirs);
        if (theirKey === contentKey(mine)) mine.dirty = false; // it had arrived
        else if (theirKey !== mine.sentKey) {
          // Edited here and on another device: both stay, side by side.
          const at = now();
          next.push({ ...theirs, id: `n-${Date.now().toString(36)}-${nanoid(8)}`, _id: null, serverAt: null, title: `${theirs.title || "Note"} (from another device)`, updatedAt: at, dirty: true, rev: 1 });
        }
        mine.serverAt = theirs.updatedAt;
        delete mine.sentKey;
      }
      // Not in the list: never sent, saved since it was asked for, or edited
      // here. What was deleted on another device goes. A note from version 4 may
      // come from another server altogether: it stays, and goes there as a new one.
      for (const n of state.items) {
        if (listed.has(n.id)) continue;
        if (n._id && n.unsure) {
          Object.assign(n, { _id: null, serverAt: null, dirty: true });
          delete n.unsure;
        } else if (n._id && !n.dirty && !settled(n)) continue;
        next.push(n);
      }
      state.items = next.sort(newestFirst);
    },
    notesListFailed(state, action) {
      state.error = action.payload || null;
    },
  },
});

export const {
  hydrateNotes,
  addNote,
  saveNote,
  removeNote,
  restoreNote,
  noteSaved,
  noteUnanswered,
  noteRefused,
  noteUnknownThere,
  noteDeleted,
  notesMoveOn,
  adoptNotes,
  notesListFailed,
} = notesSlice.actions;

export default notesSlice.reducer;
