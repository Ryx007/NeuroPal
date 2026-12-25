"use client";
// The app's addresses, and the few signals its parts send each other.
let current: string | null = null;
let previous: string | null = null;

/** The shell calls this on every route change. */
export function rememberPath(path: string) {
  if (path === current) return;
  previous = current;
  current = path;
}

/** The in-app page before the current one (null after a fresh load). */
export function previousAppPath(): string | null {
  return previous;
}

/** Trailing slash: the static export serves folders. */
export const ROUTES = {
  home: "/app/",
  library: "/app/library/",
  pal: "/app/pal/",
  settings: "/app/settings/",
  calm: "/app/calm/",
  read: "/app/read/",
} as const;

/** The reader for one document; with `open`, straight into Ask or reading aloud. */
export const readerHref = (id: string, open?: "ask" | "listen") => `${ROUTES.read}?doc=${encodeURIComponent(id)}${open ? `&${open}=1` : ""}`;

/** Open the calming steps over whatever is on the screen. The shell shows them from code that is already here: no connection needed. */
export const CALM_EVENT = "np:calm";
export const openCalm = () => window.dispatchEvent(new Event(CALM_EVENT));

/** "g then h" is the shell's: until this moment the next letter isn't the reader's (performance.now()). */
export const goChord = { until: 0 };

/** Ask the shell to open the keyboard shortcuts list (window event). */
export const SHORTCUTS_EVENT = "np:shortcuts";
