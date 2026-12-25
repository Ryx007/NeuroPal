"use client";
// The web app's frame. Home, Library, Pal, Settings, and Calm as the last
// one everywhere: a bar at the bottom of a phone, a rail from 700 px, a
// sidebar from 1100. The reader, the calming steps and Sign-in have the whole
// window to themselves.
//
// Also here, for every page: the sign-in gate, the calming steps over
// whatever is open, one quiet line when there is no connection or a new
// version, the keyboard shortcuts, the voice for screen readers, the "Sit
// with me" watcher, the session check that keeps the token fresh, and what
// was read or marked without a connection going out when there is one.
// The signed-in account's personal things (lib/neuropal/localData.ts) show
// only once they are that account's, and the look follows the account
// (lib/neuropal/lookSync.ts).
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useEffect, useId, useState, type ReactNode } from "react";
import { useAppearance } from "@/components/AppearanceProvider";
import { hostOf } from "@/lib/api";
import { refreshSession } from "@/lib/neuropal/account";
import { currentSession } from "@/lib/neuropal/client";
import { checkServer, useConnection } from "@/lib/neuropal/connection";
import { useDaySync } from "@/lib/neuropal/daySync";
import { claimLocalData } from "@/lib/neuropal/localData";
import { normalizePal, palSay } from "@/lib/neuropal/look";
import { startLookSync } from "@/lib/neuropal/lookSync";
import { tickSit, useSit } from "@/lib/neuropal/palState";
import { usePrefs } from "@/lib/neuropal/prefs";
import { useUnsent } from "@/lib/neuropal/reader/unsent";
import { useAppSession, useLocalData } from "@/lib/neuropal/session";
import { CalmLayer } from "./calm/CalmLayer";
import { announce } from "./common/announce";
import { Announcer } from "./common/Announcer";
import { goChord, openCalm, rememberPath, ROUTES, SHORTCUTS_EVENT } from "./common/appNav";
import { Kbd } from "./common/bits";
import { CloudOffIcon, HomeIcon, LeafIcon, LibraryIcon, PalIcon, RefreshIcon, SettingsIcon } from "./common/icons";
import { ShortcutsDialog } from "./common/ShortcutsDialog";
import { SignIn } from "./common/SignIn";
import { Updates } from "./common/Updates";
import styles from "./shell.module.css";

const NAV = [
  { href: ROUTES.home, label: "Home", key: "H", Icon: HomeIcon },
  { href: ROUTES.library, label: "Library", key: "L", Icon: LibraryIcon },
  { href: ROUTES.pal, label: "Pal", key: "P", Icon: PalIcon },
  { href: ROUTES.settings, label: "Settings", key: "S", Icon: SettingsIcon },
] as const;

const GO: Record<string, string> = { h: ROUTES.home, l: ROUTES.library, p: ROUTES.pal, s: ROUTES.settings };
const CHORD_MS = 1500;

const norm = (p: string) => p.replace(/\/+$/, "") || "/";

// One session check per token (a refreshed token is a new one).
let lastChecked: string | null = null;

export function AppShell({ children }: { children: ReactNode }) {
  const path = norm(usePathname() || "/app");
  const { ready, signedIn, base, account } = useAppSession();
  const localData = useLocalData(account);
  const { shortcuts } = usePrefs();
  const calm = path === norm(ROUTES.calm);
  const reading = path === norm(ROUTES.read);
  const gate = ready && !signedIn && !calm;

  // The look follows the signed-in account, both ways. Never on the calming
  // steps (no network there); a change still waiting goes up on the next page.
  useEffect(() => (calm ? undefined : startLookSync()), [calm]);
  useDaySync(!calm); // the day too (lib/neuropal/daySync.ts), by the same rule
  useUnsent(!calm && signedIn && localData === "ok");

  useEffect(() => rememberPath(path), [path]);

  // Ask the server who we are once per token: fresher details, a refreshed
  // token when it's due, and a 401 ends a session that was signed out
  // elsewhere. Never on the calming steps (no network there).
  useEffect(() => {
    if (!signedIn || calm) return;
    const token = currentSession()?.token ?? null;
    if (!token || token === lastChecked) return;
    lastChecked = token;
    refreshSession().catch(() => undefined);
  }, [signedIn, calm]);

  useGateTitle(gate);

  const content = !ready ? null : calm ? (
    children
  ) : !signedIn ? (
    <SignIn />
  ) : localData === "ok" ? (
    children
  ) : localData === "elsewhere" && account ? (
    <OtherAccountHere account={account} />
  ) : null;
  const alone = calm || gate || (reading && localData === "ok");

  return (
    <div className={styles.shell} data-alone={alone || undefined}>
      {alone ? null : (
        <>
          <a className="np-skip" href="#app-main">
            Skip to content
          </a>
          <nav aria-label="App" className={styles.nav}>
            <Link href={ROUTES.home} className={styles.brand} tabIndex={-1} aria-hidden="true">
              NeuroPal
            </Link>
            <ul>
              {NAV.map(({ href, label, key, Icon }) => (
                <li key={href}>
                  <Link href={href} className={styles.navLink} aria-current={path === norm(href) ? "page" : undefined} title={shortcuts ? `${label} (G, then ${key})` : undefined}>
                    <Icon />
                    <span>{label}</span>
                  </Link>
                </li>
              ))}
              <li className={styles.calmItem}>
                <a
                  href={ROUTES.calm}
                  className={styles.navLink}
                  title={shortcuts ? "Calming steps (C)" : undefined}
                  onClick={(e) => {
                    if (e.metaKey || e.ctrlKey || e.shiftKey) return;
                    e.preventDefault();
                    openCalm();
                  }}
                >
                  <LeafIcon />
                  <span>Calm</span>
                </a>
              </li>
            </ul>
          </nav>
        </>
      )}
      <div className={styles.content}>
        {calm ? null : (
          <div className={styles.notices}>
            <ConnectionNotice signedIn={ready && signedIn} base={base} reading={reading} />
            <Updates />
          </div>
        )}
        <main id="app-main" tabIndex={-1} className={alone ? undefined : styles.main}>
          {content}
        </main>
      </div>
      {calm ? null : <CalmLayer />}
      <Shortcuts enabled={shortcuts} calm={calm} />
      <SitWatcher />
      <Announcer />
    </div>
  );
}

// Signed out on an app page: the tab says so too. Next sets each page's title
// (also after this runs), so the title is held while signed out and the
// page's own comes back after signing in.
function useGateTitle(gate: boolean) {
  useEffect(() => {
    if (!gate) return;
    const want = "Sign in · NeuroPal";
    let pageTitle: string | null = null;
    const hold = () => {
      if (document.title === want) return;
      pageTitle = document.title;
      document.title = want;
    };
    hold();
    const watch = new MutationObserver(hold);
    watch.observe(document.head, { subtree: true, childList: true, characterData: true });
    return () => {
      watch.disconnect();
      if (pageTitle) document.title = pageTitle;
    };
  }, [gate]);
}

// ---- keys: g then h, l, p or s; c; ? ---------------------------------------------------

function Shortcuts({ enabled, calm }: { enabled: boolean; calm: boolean }) {
  const router = useRouter();
  const [helpOpen, setHelpOpen] = useState(false);
  const [hint, setHint] = useState(false);

  // Settings › Keyboard can open the list too.
  useEffect(() => {
    const open = () => setHelpOpen(true);
    window.addEventListener(SHORTCUTS_EVENT, open);
    return () => window.removeEventListener(SHORTCUTS_EVENT, open);
  }, []);

  // Never while typing, with a modifier held, or inside a dialog.
  useEffect(() => {
    if (!enabled) return;
    let timer = 0;
    const clear = () => {
      goChord.until = 0;
      window.clearTimeout(timer);
      setHint(false);
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.defaultPrevented || e.ctrlKey || e.metaKey || e.altKey || e.isComposing) return;
      const t = e.target instanceof HTMLElement ? e.target : null;
      if (t && (t.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName))) return;
      if (document.querySelector("dialog[open]")) return;
      const k = e.key.toLowerCase();
      if (e.key === "?") {
        e.preventDefault();
        clear();
        setHelpOpen(true);
        return;
      }
      if (performance.now() < goChord.until && GO[k]) {
        e.preventDefault();
        clear();
        router.push(GO[k]);
        return;
      }
      if (e.shiftKey) return;
      if (k === "g") {
        goChord.until = performance.now() + CHORD_MS;
        setHint(true);
        window.clearTimeout(timer);
        timer = window.setTimeout(clear, CHORD_MS);
        return;
      }
      clear();
      if (k === "c" && !calm) {
        e.preventDefault();
        openCalm();
      }
    };
    window.addEventListener("keydown", onKey);
    return () => {
      window.removeEventListener("keydown", onKey);
      window.clearTimeout(timer);
    };
  }, [enabled, calm, router]);

  return (
    <>
      {hint ? (
        <p className={styles.goHint} aria-hidden="true">
          Go to <Kbd>H</Kbd> Home <Kbd>L</Kbd> Library <Kbd>P</Kbd> Pal <Kbd>S</Kbd> Settings
        </p>
      ) : null}
      <ShortcutsDialog open={helpOpen} onClose={() => setHelpOpen(false)} />
    </>
  );
}

// ---- another account took this browser, in another tab ------------------------------

// This browser keeps one account's day, chat and notes at a time. When an
// account signs in in another tab, this tab stops showing them (they are
// that account's now) until the person here chooses to continue.
function OtherAccountHere({ account }: { account: string }) {
  const id = useId();
  return (
    <section className={styles.elsewhere} aria-labelledby={`${id}-title`}>
      <h1 id={`${id}-title`} className="np-title">
        Another account is open in this browser
      </h1>
      <p>
        Someone signed in with a different account in another tab. This browser keeps one account’s things at a time, so yours were cleared from
        it. They are still on your server.
      </p>
      <p>Continuing here clears the other account’s things from this browser, and its tab will show this message.</p>
      <div>
        <button type="button" className="np-btn" onClick={() => claimLocalData(account)}>
          Continue here
        </button>
      </div>
    </section>
  );
}

// ---- offline / server unreachable -------------------------------------------------

function ConnectionNotice({ signedIn, base, reading }: { signedIn: boolean; base: string; reading: boolean }) {
  const c = useConnection();
  // The reader says itself what doesn't work without a connection.
  const show = !reading && (!c.online || (signedIn && c.server === "unreachable"));
  return (
    <div role="status">
      {show ? (
        <div className={styles.notice}>
          <CloudOffIcon />
          <p>{!c.online ? "You’re offline." : `Can’t reach your NeuroPal server${base ? ` at ${hostOf(base)}` : ""}.`} Saved documents, your day and the calming steps still work.</p>
          {c.online ? (
            <button
              type="button"
              className="np-btn np-btn--ghost np-btn--small"
              aria-disabled={c.checking}
              onClick={() => {
                if (c.checking) return;
                void checkServer().then((ok) => announce(ok ? "Connected again." : "Still can’t reach the server."));
              }}
            >
              <RefreshIcon />
              {c.checking ? "Checking…" : "Try again"}
            </button>
          ) : null}
        </div>
      ) : null}
    </div>
  );
}

// ---- "Sit with me": the halfway check-in and the end, on any page ------------------------

function SitWatcher() {
  const { sit } = useSit();
  const { appearance } = useAppearance();
  const pal = normalizePal(appearance.pal);
  const sitId = sit?.id ?? null;
  const ended = Boolean(sit?.endedAt);
  const palName = pal.name;
  const talk = pal.talk;

  useEffect(() => {
    if (!sitId) return;
    const say = { name: palName, talk };
    const tick = () => {
      const ev = tickSit(Date.now());
      if (ev === "asked") announce(`${palName}: ${palSay(say, "sitCheck")}`);
      else if (ev === "ended") announce(`${palName}: ${palSay(say, "sitEnd")}`);
    };
    tick();
    const t = window.setInterval(tick, ended ? 60_000 : 1000);
    return () => window.clearInterval(t);
  }, [sitId, ended, palName, talk]);

  return null;
}
