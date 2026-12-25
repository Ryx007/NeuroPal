// Bookmarks, highlights and notes of one document. They live on this phone first
// and are sent in the background: only what changed since the server last
// answered, deletions as tombstones; its answer (the whole list) is merged with
// ours, never put in its place (docs/READER-UX.md §6).
import { liveAnnotations, mergeAnnotations } from "../reader-core/index";
import { syncMarks } from "../services/network";
import { savedMarks, saveMarks } from "./offline";
import { samePerson } from "./person";

const AT_ONCE = 500;

const stamp = (a) => (a.deletedAt && a.deletedAt > a.updatedAt ? a.deletedAt : a.updatedAt);

/** Send the changed ones. Returns the server's list and what was sent (id → stamp). */
export async function exchange(id, items, dirty) {
  const todo = items.filter((a) => dirty.has(a.id));
  const sent = new Map();
  let answer = [];
  let i = 0;
  do {
    const batch = todo.slice(i, i + AT_ONCE);
    answer = (await syncMarks(id, batch)).items;
    for (const a of batch) sent.set(a.id, stamp(a));
    i += AT_ONCE;
  } while (i < todo.length);
  return { answer: Array.isArray(answer) ? answer : [], sent };
}

export class Marks {
  constructor(id, onChange) {
    this.id = id;
    this.same = samePerson();
    this.tell = () => onChange(liveAnnotations(this.all));
    this.all = []; // deleted ones included
    this.dirty = new Set();
    this.timer = null;
    this.fails = 0;
    this.running = null;
    this.stopped = false;
  }

  async load() {
    const saved = await savedMarks(this.id);
    if (!saved) return;
    this.all = mergeAnnotations(this.all, saved.items);
    for (const id of saved.dirty || []) this.dirty.add(id);
    this.tell();
  }

  /** The person changed something: `next` is the whole new list. */
  change(next) {
    const before = new Map(this.all.map((a) => [a.id, stamp(a)]));
    for (const a of next) if (before.get(a.id) !== stamp(a)) this.dirty.add(a.id);
    this.all = next;
    this.tell();
    this.keep();
    this.soon(1200);
  }

  keep() {
    return saveMarks({ id: this.id, items: this.all, dirty: [...this.dirty] });
  }

  soon(ms) {
    clearTimeout(this.timer);
    if (!this.stopped) this.timer = setTimeout(() => this.sync(), ms);
  }

  /** Exchange with the server: on opening, on coming back, and after changes. */
  sync() {
    this.running ??= this.run().finally(() => {
      this.running = null;
    });
    return this.running;
  }

  /** The app goes to the background or the document closes: what is still to send goes now. */
  flush() {
    if (this.dirty.size) this.sync();
  }

  async run() {
    clearTimeout(this.timer);
    try {
      const { answer, sent } = await exchange(this.id, this.all, this.dirty);
      if (!this.same()) return; // they wait in their own folder and go again
      // Changed again while it was on its way: that still has to go.
      for (const a of this.all) if (sent.get(a.id) === stamp(a)) this.dirty.delete(a.id);
      const merged = mergeAnnotations(this.all, answer);
      this.fails = 0;
      const same = merged.length === this.all.length && merged.every((a, i) => a.id === this.all[i].id && stamp(a) === stamp(this.all[i]));
      if (!same) {
        this.all = merged;
        this.tell();
      }
      if (!same || sent.size) await this.keep();
      if (this.dirty.size) this.soon(1200);
    } catch {
      // They are safe here; again, slower and slower. A connection that comes back asks at once.
      if (this.dirty.size) this.soon(Math.min(300000, 5000 * 3 ** this.fails++));
    }
  }

  stop() {
    clearTimeout(this.timer);
    this.stopped = true;
    this.flush();
  }
}
