/** The site can live under a sub-path (NEXT_PUBLIC_BASE_PATH, see next.config.ts). Next adds it to links and pages; files we ask for by name need it here. */
export const BASE_PATH = (process.env.NEXT_PUBLIC_BASE_PATH || "").replace(/\/+$/, "");

export const withBase = (path: string) => `${BASE_PATH}${path}`;
