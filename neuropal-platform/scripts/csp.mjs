// The site's content policy, in one place: serve.mjs sends it as a header and
// the app's layout carries it as a <meta> for hosts that can't send headers.
// Kept beside serve.mjs because the container runs those two files alone.
//
// What it has to allow, and why:
//   https: for servers     people type in their own NeuroPal server on Sign-in,
//                          and a book's pictures, styles, fonts and <base> come
//                          from it. Plain http only for the address this build
//                          was made for and, unless that one is https (the real
//                          site), for a server on the same computer.
//   'unsafe-inline'        every exported page has inline scripts that change
//                          with the build, and a chapter's page (an <iframe
//                          srcdoc>) inherits this policy. A book's own scripts
//                          stay blocked by the chapter's policy (its nonce). A
//                          hash here would switch 'unsafe-inline' off.
//   frame-src 'none'       a chapter is written into the page, never loaded: a
//                          book can't send its frame to another address.
const LOOPBACK = ["http://localhost:*", "http://127.0.0.1:*"];

/** @param {string} address @returns {URL | null} */
function parse(address) {
  try {
    return new URL(address);
  } catch {
    return null;
  }
}

const isLoopback = (host) => host === "localhost" || host === "127.0.0.1";
const isLocalRun = (own) => own?.protocol !== "https:";

/**
 * May a page with this policy talk to this server?
 * @param {string} server  what someone typed in
 * @param {string} [api]   the address this build was made for
 */
export function allowsServer(server, api = "") {
  const s = parse(server);
  const own = parse(api);
  if (!s) return false;
  return s.protocol === "https:" || s.origin === own?.origin || (isLoopback(s.hostname) && isLocalRun(own));
}

/**
 * @param {string} [api]                the API's address (NEXT_PUBLIC_API_BASE_URL, NP_API_ORIGIN)
 * @param {{ header?: boolean }} [opts] a <meta> can't say who may frame the page
 */
export function contentPolicy(api = "", { header = false } = {}) {
  const own = parse(api);
  const servers = ["https:", ...(isLocalRun(own) ? LOOPBACK : []), ...(own?.protocol === "http:" && !isLoopback(own.hostname) ? [own.origin] : [])].join(" ");
  return [
    "default-src 'self'",
    "script-src 'self' 'unsafe-inline'",
    `style-src 'self' 'unsafe-inline' ${servers}`,
    `img-src 'self' data: blob: ${servers}`,
    `font-src 'self' data: ${servers}`,
    `media-src 'self' data: blob: ${servers}`,
    `connect-src 'self' ${servers}`,
    "frame-src 'none'",
    "worker-src 'self'",
    "manifest-src 'self'",
    "object-src 'none'",
    `base-uri 'self' ${servers}`,
    "form-action 'self'",
    ...(header ? ["frame-ancestors 'none'"] : []),
  ].join("; ");
}
