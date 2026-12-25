"use client";
// Account: who is signed in, staying signed in on this device, a new
// password, signing out here or everywhere (asks first: it can't be undone).
// A server for one person has no account, only "Disconnect".
import { useId, useState, type FormEvent } from "react";
import { hostOf, saveSession, userLabel } from "@/lib/api";
import { changePassword, logoutEverywhere } from "@/lib/neuropal/account";
import { ApiError, currentSession, errorText } from "@/lib/neuropal/client";
import { moveChat } from "@/lib/neuropal/palState";
import { signOutHere, useAppSession } from "@/lib/neuropal/session";
import { announce } from "../common/announce";
import { Dialog } from "../common/Dialog";
import { PasswordField } from "../common/PasswordField";
import { SwitchRow } from "./SwitchRow";
import styles from "./settings.module.css";

const PASSWORD_MIN = 8;

export function AccountTopic() {
  const id = useId();
  const { user, base, kept, local } = useAppSession();
  const [asking, setAsking] = useState(false);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState("");
  const [password, setPassword] = useState<"open" | "saved" | null>(null);

  if (local) {
    return (
      <>
        <p>The server at {hostOf(base)} is for one person: it has no account and no password.</p>
        <div className={styles.row}>
          <button type="button" className="np-btn np-btn--ghost" onClick={signOutHere}>
            Disconnect
          </button>
        </div>
      </>
    );
  }

  const everywhere = async () => {
    if (busy) return;
    setBusy(true);
    setProblem("");
    try {
      await logoutEverywhere();
      setAsking(false);
      signOutHere();
      announce("Signed out on every device.");
    } catch (e) {
      setProblem(errorText(e));
    } finally {
      setBusy(false);
    }
  };

  const name = user?.name || user?.displayName;
  return (
    <>
      <div>
        <p className={styles.name}>{name || userLabel(user)}</p>
        {name && user?.email ? <p className="np-muted">{user.email}</p> : null}
      </div>
      <SwitchRow
        label="Keep me signed in on this device"
        help={kept ? "Until you sign out. Only on a device you trust." : "Off: closing this tab signs you out."}
        checked={kept}
        onChange={(keep) => {
          const s = currentSession();
          if (!s) return;
          saveSession(s, { keep });
          moveChat(keep);
          announce(keep ? "You’ll stay signed in on this device." : "Signed in for this tab only now.");
        }}
      />
      {password === "open" ? (
        <NewPassword onDone={(saved) => setPassword(saved ? "saved" : null)} />
      ) : (
        <div>
          <button type="button" className="np-btn np-btn--ghost" onClick={() => setPassword("open")}>
            Change the password
          </button>
          {password === "saved" ? (
            <p className={styles.after} role="status">
              Changed. Every other device was signed out.
            </p>
          ) : null}
        </div>
      )}
      <div className={styles.row}>
        <button type="button" className="np-btn np-btn--ghost" onClick={signOutHere}>
          Sign out
        </button>
        <button type="button" className="np-btn np-btn--quiet" onClick={() => setAsking(true)}>
          Sign out everywhere
        </button>
      </div>
      <Dialog open={asking} onClose={() => setAsking(false)} title="Sign out everywhere?" labelledBy={`${id}-all`}>
        <p>On every device and browser, this one too.</p>
        {problem ? <p role="alert">{problem}</p> : null}
        <div className={styles.row}>
          <button type="button" className="np-btn" onClick={() => void everywhere()} aria-disabled={busy || undefined}>
            {busy ? "Signing out…" : "Sign out everywhere"}
          </button>
          <button type="button" className="np-btn np-btn--quiet" onClick={() => setAsking(false)} data-autofocus>
            Cancel
          </button>
        </div>
      </Dialog>
    </>
  );
}

function NewPassword({ onDone }: { onDone: (saved: boolean) => void }) {
  const id = useId();
  const [current, setCurrent] = useState("");
  const [next, setNext] = useState("");
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<{ at: "current" | "next" | "all"; text: string } | null>(null);

  const save = async (e: FormEvent) => {
    e.preventDefault();
    if (busy) return;
    if (!current || next.length < PASSWORD_MIN) {
      setProblem(current ? { at: "next", text: `Use at least ${PASSWORD_MIN} characters.` } : { at: "current", text: "Type your current password first." });
      return;
    }
    setProblem(null);
    setBusy(true);
    try {
      await changePassword(current, next);
      onDone(true);
    } catch (err) {
      const status = err instanceof ApiError ? err.status : 0;
      setProblem(status === 401 ? { at: "current", text: "That isn’t your current password." } : { at: status === 400 || status === 422 ? "next" : "all", text: errorText(err) });
      setCurrent("");
      setBusy(false);
    }
  };
  const said = (at: "current" | "next") =>
    problem?.at === at ? (
      <p id={`${id}-problem`} className={styles.problem} role="alert">
        {problem.text}
      </p>
    ) : null;

  return (
    <form className={styles.form} onSubmit={save} noValidate>
      <div>
        <label htmlFor={`${id}-current`} className="np-field-label">
          Current password
        </label>
        <PasswordField id={`${id}-current`} value={current} onChange={setCurrent} autoComplete="current-password" invalid={problem?.at === "current"} describedBy={problem?.at === "current" ? `${id}-problem` : undefined} />
        {said("current")}
      </div>
      <div>
        <label htmlFor={`${id}-next`} className="np-field-label">
          New password, at least {PASSWORD_MIN} characters
        </label>
        <PasswordField id={`${id}-next`} value={next} onChange={setNext} autoComplete="new-password" invalid={problem?.at === "next"} describedBy={problem?.at === "next" ? `${id}-problem` : undefined} />
        {said("next")}
      </div>
      {problem?.at === "all" ? <p role="alert">{problem.text}</p> : null}
      <div className={styles.row}>
        <button type="submit" className="np-btn" aria-disabled={busy || undefined}>
          {busy ? "Saving…" : "Save"}
        </button>
        <button type="button" className="np-btn np-btn--quiet" onClick={() => onDone(false)}>
          Cancel
        </button>
      </div>
    </form>
  );
}
