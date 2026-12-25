"use client";
// Sign-in, one column. The server comes from the build and can be changed
// right here, so a wrong address is never a dead end; its /auth/config
// decides what to show (sign in, a new account with an invite code, or
// nothing to sign in to on a server for one person). What went wrong stands
// under its field. The password is never kept. The calming steps are one tap
// away without an account.
import { useEffect, useId, useState, type FormEvent, type ReactNode } from "react";
import { useAppearance } from "@/components/AppearanceProvider";
import { apiBaseStore, hostOf, parseBase, saveSession, unreachableServer, userLabel, type PublicUser } from "@/lib/api";
import { authConfig, fetchMe, register, signIn } from "@/lib/neuropal/account";
import { ApiError } from "@/lib/neuropal/client";
import { clearSessionNotice, type SessionNotice } from "@/lib/neuropal/localData";
import { ownerStore } from "@/lib/neuropal/owner";
import { normalizePal } from "@/lib/neuropal/look";
import { useSessionNotice } from "@/lib/neuropal/session";
import { useStored } from "@/lib/store";
import { announce } from "./announce";
import { openCalm } from "./appNav";
import { Switch } from "./bits";
import { LeafIcon } from "./icons";
import { PalAvatar } from "./PalAvatar";
import { PasswordField } from "./PasswordField";
import { useNow } from "./useNow";
import styles from "./signin.module.css";

const PASSWORD_MIN = 8;

type Server = { state: "asking" } | { state: "ok"; localMode: boolean; signup: "invite" | "open" | "closed" } | { state: "down" };
type Place = "server" | "email" | "password" | "invite" | "form";
interface Problem {
  at: Place;
  text: string;
}

const sentence = (s: string) => {
  const t = s.trim();
  return `${t.charAt(0).toUpperCase()}${t.slice(1)}${/[.?!…]$/.test(t) ? "" : "."}`;
};

/** How the last session ended, in plain words. */
function noticeText(n: SessionNotice): string {
  if (n.reason === "deleted") return "Your account is deleted, and everything in it.";
  const parts = [n.reason === "ended" ? "Your session ended. Sign in again: what you wrote is still here." : "Signed out. Your day and the chat with Pal were cleared from this browser."];
  if (n.stopped) parts.push(`${n.stopped === 1 ? "An upload that wasn’t finished was" : `${n.stopped} uploads that weren’t finished were`} stopped.`);
  return parts.join(" ");
}

/** Only what the app shows of the account is kept with the session. */
const publicUser = (u: PublicUser | null): PublicUser | null => (u ? { id: u.id, email: u.email, name: u.name, displayName: u.displayName } : null);

function whatWentWrong(e: unknown, host: string, signingUp: boolean): Problem {
  if (!(e instanceof ApiError)) return { at: "form", text: "Something went wrong. Try again." };
  if (e.offline) {
    if (typeof navigator !== "undefined" && navigator.onLine === false) return { at: "form", text: "You’re offline. Connect, then try again." };
    if (/took too long/.test(e.message)) return { at: "form", text: "The server took too long to answer. Try again in a moment." };
    return { at: "server", text: `${host} can’t be reached. Check the address, and that this device can get to it.` };
  }
  if (e.status === 429) return { at: "form", text: "Too many tries." };
  if (!signingUp && e.status === 401) return { at: "password", text: "That email and password don’t match an account here." };
  if (signingUp && e.status === 403) return /invite/i.test(e.message) ? { at: "invite", text: "That invite code isn’t right. Ask whoever runs this server." } : { at: "form", text: "New accounts are closed on this server." };
  if (signingUp && e.status === 409) return { at: "email", text: "There is already an account with that email. Sign in instead." };
  if (e.status === 400 || e.status === 422) return { at: "form", text: sentence(e.message) };
  return { at: "form", text: "The server couldn’t do that just now. Try again in a moment." };
}

export function SignIn() {
  const id = useId();
  const base = useStored(apiBaseStore);
  const host = base ? hostOf(base) : "";
  const { appearance } = useAppearance();
  const pal = normalizePal(appearance.pal);
  const now = useNow(1000);
  const notice = useSessionNotice();

  const [servers, setServers] = useState<Record<string, Server>>({});
  const [again, setAgain] = useState(0);
  const [address, setAddress] = useState<string | null>(base ? null : "");
  const [signingUp, setSigningUp] = useState(false);
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [invite, setInvite] = useState("");
  // (someone who was kept signed in here, until the server ended it, goes on like that)
  const [keep, setKeep] = useState(() => ownerStore.get() !== null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<Problem | null>(null);
  const [waitUntil, setWaitUntil] = useState(0);

  // (it appears with the page: say it once)
  const said = notice ? noticeText(notice) : "";
  useEffect(() => {
    if (said) announce(said);
  }, [said, notice?.id]);

  const key = `${base}#${again}`;
  const server: Server = base ? (servers[key] ?? { state: "asking" }) : { state: "down" };
  useEffect(() => {
    if (!base) return;
    const ctrl = new AbortController();
    const set = (s: Server) => !ctrl.signal.aborted && setServers((m) => ({ ...m, [key]: s }));
    authConfig(ctrl.signal).then(
      (c) => set({ state: "ok", localMode: Boolean(c?.localMode), signup: c?.signup === "open" || c?.signup === "closed" ? c.signup : "invite" }),
      // (an older server without /config has accounts with an invite)
      (e: unknown) => set(e instanceof ApiError && e.status === 404 ? { state: "ok", localMode: false, signup: "invite" } : { state: "down" }),
    );
    return () => ctrl.abort();
  }, [base, key]);

  const localMode = server.state === "ok" && server.localMode;
  const signup = server.state === "ok" ? server.signup : "invite";
  const creating = signingUp && signup !== "closed";
  const wait = Math.max(0, Math.ceil((waitUntil - now) / 1000));

  const finish = (token: string, user: PublicUser | null, local = false) => {
    clearSessionNotice();
    saveSession({ token, base, user: publicUser(user), ...(local ? { local: true } : {}) }, { keep });
    announce(local ? "Connected." : `Signed in as ${userLabel(user)}.`);
    // The page takes over: start screen readers at its content.
    window.setTimeout(() => document.getElementById("app-main")?.focus(), 50);
  };

  const attempt = async (act: () => Promise<void>) => {
    if (busy || wait) return;
    const blocked = base ? unreachableServer(base) : "Type your server’s address first.";
    if (blocked) {
      setAddress(base);
      setProblem({ at: "server", text: blocked });
      return;
    }
    setBusy(true);
    setProblem(null);
    try {
      await act();
    } catch (e) {
      if (e instanceof ApiError && e.status === 429) setWaitUntil(Date.now() + (e.retryAfter ?? 60) * 1000);
      setPassword("");
      setProblem(whatWentWrong(e, host, creating));
    }
    setBusy(false);
  };

  const submit = (e: FormEvent) => {
    e.preventDefault();
    const missing: Problem | null = !email.trim()
      ? { at: "email", text: "Type your email." }
      : !password
        ? { at: "password", text: "Type your password." }
        : creating && password.length < PASSWORD_MIN
          ? { at: "password", text: `Use at least ${PASSWORD_MIN} characters.` }
          : creating && signup === "invite" && !invite.trim()
            ? { at: "invite", text: "Type the invite code you were given." }
            : null;
    if (missing) {
      setProblem(missing);
      document.getElementById(`${id}-${missing.at}`)?.focus();
      return;
    }
    void attempt(async () => {
      const r = creating ? await register(email.trim(), password, name.trim(), invite.trim()) : await signIn(email.trim(), password);
      if (!r?.token) throw new ApiError("The server answered, but without a sign-in.", 500);
      setPassword("");
      finish(r.token, r.user ?? null);
    });
  };

  // A server for one person: the placeholder token means nothing there (and
  // one that asks for accounts later answers 401).
  const goIn = () =>
    void attempt(async () => {
      finish("local-mode", await fetchMe(), true);
    });

  const useAddress = (e: FormEvent) => {
    e.preventDefault();
    const r = parseBase(address ?? "");
    const wrong = r.ok ? unreachableServer(r.base) : r.error;
    if (!r.ok || wrong) {
      setProblem({ at: "server", text: wrong ?? "" });
      return;
    }
    setProblem(null);
    if (r.base === base) setAgain((n) => n + 1);
    else apiBaseStore.set(r.base);
    setAddress(null);
  };

  const field = (at: Place, label: ReactNode, control: (o: { id: string; invalid: boolean; describedBy?: string }) => ReactNode) => (
    <div>
      <label htmlFor={`${id}-${at}`} className="np-field-label">
        {label}
      </label>
      {control({ id: `${id}-${at}`, invalid: problem?.at === at, describedBy: problem?.at === at ? `${id}-problem` : undefined })}
      {wrong(at)}
    </div>
  );
  const wrong = (at: Place) =>
    problem?.at === at ? (
      <p id={`${id}-problem`} className={styles.problem} role="alert">
        {problem.text}
        {at === "form" && wait ? ` Try again in ${wait} s.` : ""}
      </p>
    ) : null;

  const stay = (
    <div className={styles.keep}>
      <div>
        <p id={`${id}-keep`}>Keep me signed in on this device</p>
        <p id={`${id}-keep-help`} className="np-help">
          Only on one you trust. Your documents then open without a connection, too.
        </p>
      </div>
      <Switch checked={keep} labelledBy={`${id}-keep`} describedBy={`${id}-keep-help`} onChange={setKeep} />
    </div>
  );

  return (
    <div className={styles.column}>
      <header className={styles.head}>
        <PalAvatar pal={pal} size={72} />
        <h1 className="np-title">{localMode ? "Open your NeuroPal" : creating ? "Create your account" : "Sign in to NeuroPal"}</h1>
      </header>
      {said ? <p>{said}</p> : null}

      {localMode ? (
        <div className={styles.form}>
          <p>This server is for one person, so there is no password.</p>
          {stay}
          {wrong("form")}
          <button type="button" className="np-btn" onClick={goIn} aria-disabled={busy || undefined}>
            {busy ? "Opening…" : "Go on"}
          </button>
        </div>
      ) : (
        <form className={styles.form} onSubmit={submit} noValidate>
          {creating ? (
            <div>
              <label htmlFor={`${id}-name`} className="np-field-label">
                Your name, if you like
              </label>
              <input id={`${id}-name`} className="np-input" type="text" autoComplete="name" maxLength={80} value={name} onChange={(e) => setName(e.target.value)} />
            </div>
          ) : null}
          {field("email", "Email", (o) => (
            <input id={o.id} className="np-input" type="email" inputMode="email" autoComplete={creating ? "email" : "username"} spellCheck={false} autoCapitalize="none" value={email} aria-invalid={o.invalid || undefined} aria-describedby={o.describedBy} onChange={(e) => setEmail(e.target.value)} />
          ))}
          {field("password", creating ? `Password, at least ${PASSWORD_MIN} characters` : "Password", (o) => (
            <PasswordField {...o} value={password} onChange={setPassword} autoComplete={creating ? "new-password" : "current-password"} />
          ))}
          {creating && signup === "invite"
            ? field("invite", "Invite code", (o) => <input id={o.id} className="np-input" type="text" autoComplete="off" spellCheck={false} autoCapitalize="none" value={invite} aria-invalid={o.invalid || undefined} aria-describedby={o.describedBy} onChange={(e) => setInvite(e.target.value)} />)
            : null}
          {stay}
          {wrong("form")}
          <button type="submit" className="np-btn" aria-disabled={busy || wait > 0 || undefined}>
            {creating ? (busy ? "Creating your account…" : "Create the account") : busy ? "Signing in…" : "Sign in"}
          </button>
          {signup === "closed" ? null : (
            <button
              type="button"
              className="np-btn np-btn--quiet"
              onClick={() => {
                setProblem(null);
                setSigningUp(!signingUp);
              }}
            >
              {creating ? "I have an account" : "Create an account"}
            </button>
          )}
        </form>
      )}

      {address === null ? (
        <div className={styles.server}>
          <p>
            Server: <b>{host}</b>
            {server.state === "down" ? ", can’t be reached" : ""}
          </p>
          {server.state === "down" ? (
            <button type="button" className="np-btn np-btn--quiet np-btn--small" onClick={() => setAgain((n) => n + 1)}>
              Try again
            </button>
          ) : null}
          <button type="button" className="np-btn np-btn--quiet np-btn--small" onClick={() => setAddress(base)}>
            Change<span className="np-sr-only"> the server</span>
          </button>
        </div>
      ) : (
        <form className={styles.form} onSubmit={useAddress} noValidate>
          {field("server", "Your server’s address", (o) => (
            <input id={o.id} className="np-input" type="url" inputMode="url" autoComplete="off" spellCheck={false} autoCapitalize="none" placeholder="api.example.org" value={address} aria-invalid={o.invalid || undefined} aria-describedby={o.describedBy} onChange={(e) => setAddress(e.target.value)} />
          ))}
          <div className={styles.server}>
            <button type="submit" className="np-btn np-btn--ghost">
              Use this address
            </button>
            {base ? (
              <button
                type="button"
                className="np-btn np-btn--quiet"
                onClick={() => {
                  setProblem(null);
                  setAddress(null);
                }}
              >
                Cancel
              </button>
            ) : null}
          </div>
        </form>
      )}
      {address === null ? wrong("server") : null}

      <button type="button" className={`np-btn np-btn--quiet ${styles.calm}`} onClick={openCalm}>
        <LeafIcon />
        Calming steps
      </button>
    </div>
  );
}
