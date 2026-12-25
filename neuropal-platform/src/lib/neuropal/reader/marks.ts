// Bookmarks, highlights and notes of one document. They live here first and
// are sent in the background: only what changed since the server last
// answered, deletions as tombstones; its answer (the whole list) is merged
// with ours, never put in its place (docs/READER-UX.md §6).
import { syncMarks } from "../documents";
import { saveMarks, savedMarks } from "../offline";
import { liveAnnotations, mergeAnnotations, type Annotation } from "./core";

const AT_ONCE = 500;

const stamp = (a: Annotation) => (a.deletedAt && a.deletedAt > a.updatedAt ? a.deletedAt : a.updatedAt);

/** Send `dirty` marks and merge the answer. Returns the new list and what is still to send. */
export async function exchange(id: string, items: Annotation[], dirty: Set<string>, leaving = false): Promise<{ answer: unknown[]; sent: Map<string, string> }> {
  const todo = items.filter((a) => dirty.has(a.id));
  const sent = new Map<string, string>();
  let answer: unknown[] = [];
  let i = 0;
  do {
    const batch = todo.slice(i, i + AT_ONCE);
    answer = (await syncMarks(id, batch, leaving)).items;
    for (const a of batch) sent.set(a.id, stamp(a));
    i += AT_ONCE;
  } while (i < todo.length);
  return { answer: Array.isArray(answer) ? answer : [], sent };
}

export class Marks {
  /** Everything, deleted ones included. */
  all: Annotation[] = [];
  private dirty = new Set<string>();
  private timer = 0;
  private fails = 0;
  private running: Promise<void> | null = null;
  private stopped = false;

  constructor(
    private id: string,
    private onChange: (live: Annotation[]) => void,
  ) {}

  async load() {
    this.stopped = false;
    const saved = await savedMarks(this.id);
    if (!saved) return;
    this.all = mergeAnnotations(this.all, saved.items);
    for (const id of saved.dirty) this.dirty.add(id);
    this.onChange(liveAnnotations(this.all));
  }

  /** The person changed something: `next` is the whole new list. */
  change(next: Annotation[]) {
    const before = new Map(this.all.map((a) => [a.id, stamp(a)]));
    for (const a of next) if (before.get(a.id) !== stamp(a)) this.dirty.add(a.id);
    this.all = next;
    this.onChange(liveAnnotations(next));
    this.keep();
    this.soon(1200);
  }

  private keep() {
    void saveMarks({ id: this.id, items: this.all, dirty: [...this.dirty] });
  }

  private soon(ms: number) {
    window.clearTimeout(this.timer);
    if (!this.stopped) this.timer = window.setTimeout(() => void this.sync(), ms);
  }

  /** Exchange with the server: on opening, on coming back, and after changes. */
  sync(leaving = false): Promise<void> {
    this.running ??= this.run(leaving).finally(() => {
      this.running = null;
    });
    return this.running;
  }

  /** The tab is hidden or closing: what is still to send goes now. */
  flush(leaving: boolean) {
    if (!this.dirty.size) return;
    // Changed after the request that is on its way left: it goes after that
    // one, or at once when there is no after.
    if (this.running && leaving) void this.run(true);
    else if (this.running) void this.running.then(() => this.flush(false));
    else void this.sync(leaving);
  }

  private async run(leaving: boolean) {
    window.clearTimeout(this.timer);
    try {
      const { answer, sent } = await exchange(this.id, this.all, this.dirty, leaving);
      // Changed again while it was on its way: that still has to go.
      for (const a of this.all) if (sent.get(a.id) === stamp(a)) this.dirty.delete(a.id);
      const merged = mergeAnnotations(this.all, answer);
      this.fails = 0;
      const same = merged.length === this.all.length && merged.every((a, i) => a.id === this.all[i].id && stamp(a) === stamp(this.all[i]));
      if (!same) {
        this.all = merged;
        this.onChange(liveAnnotations(merged));
      }
      if (!same || sent.size) this.keep();
      if (this.dirty.size) this.soon(1200);
    } catch {
      // They are safe here; try again, slower and slower. Coming back online asks at once.
      if (this.dirty.size) this.soon(Math.min(300000, 5000 * 3 ** this.fails++));
    }
  }

  stop() {
    window.clearTimeout(this.timer);
    this.stopped = true;
    this.flush(false);
  }
}
