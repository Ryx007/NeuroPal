"use client";
// "Talk": a plain conversation with Pal (POST /api/pal/chat). Every message
// goes through the crisis check first: one that sounds like a crisis is
// never sent; Pal answers here, with the calming steps and people to call.
// The server's own crisis reply is shown the same way.
import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { ApiError } from "@/lib/neuropal/client";
import { currentState, type DayData } from "@/lib/neuropal/day";
import { palSay, type PalLook } from "@/lib/neuropal/look";
import { currentAccount, personalOpen } from "@/lib/neuropal/owner";
import { clearPalChat, palChat } from "@/lib/neuropal/pal";
import { chatContext, CRISIS_REPLY, looksLikeCrisis, MESSAGE_MAX_CHARS } from "@/lib/neuropal/palLogic";
import { CHAT_SHOWN, clearLocalChat, pushChat, useChat } from "@/lib/neuropal/palState";
import { announce } from "../common/announce";
import { HelpLines } from "../common/HelpLines";
import { openCalm } from "../common/appNav";
import { LeafIcon, SendIcon } from "../common/icons";
import styles from "./pal.module.css";

function sorry(pal: PalLook, e: unknown): string {
  if (e instanceof ApiError && e.offline) return palSay(pal, "talkOffline");
  if (e instanceof ApiError && e.status === 429) return e.message || "That’s a lot of chat for now. The other tools still work.";
  return palSay(pal, "talkError");
}

export function TalkPanel({ pal, day }: { pal: PalLook; day: DayData }) {
  const id = useId();
  const chat = useChat();
  const [draft, setDraft] = useState("");
  const [busy, setBusy] = useState(false);
  const [clearing, setClearing] = useState<"ask" | string | null>(null);
  const input = useRef<HTMLInputElement>(null);
  const list = useRef<HTMLOListElement>(null);
  const here = useRef(true);

  useEffect(() => {
    here.current = true;
    return () => {
      here.current = false;
    };
  }, []);
  // The newest message in view.
  useEffect(() => {
    list.current?.lastElementChild?.scrollIntoView({ block: "nearest" });
  }, [chat.length, busy]);

  const send = async (e: FormEvent) => {
    e.preventDefault();
    const text = draft.trim();
    if (!text || busy) return;
    setDraft("");
    setClearing(null);
    // The answer belongs to whoever asked: signed out meanwhile, it is
    // dropped, never shown to the next person.
    const who = currentAccount();
    pushChat({ role: "user", text }, who);
    if (looksLikeCrisis(text)) {
      pushChat({ role: "pal", text: CRISIS_REPLY, crisis: true, local: true });
      announce(`${pal.name}: ${CRISIS_REPLY}`, { assertive: true });
      return;
    }
    setBusy(true);
    announce(`${pal.name} is thinking…`);
    let reply: string;
    let crisis = false;
    try {
      const now = new Date();
      const r = await palChat(text, chatContext({ state: currentState(day, now), now, anchors: day.anchors, tasks: day.tasks, pal }));
      reply = r?.reply || palSay(pal, "talkError");
      crisis = Boolean(r?.crisis);
      if (!personalOpen(who)) return;
      pushChat({ role: "pal", text: reply, crisis, local: !r?.reply }, who);
    } catch (err) {
      if (!personalOpen(who)) return;
      reply = sorry(pal, err);
      pushChat({ role: "pal", text: reply, local: true }, who);
    }
    if (!here.current) return; // closed meanwhile: don't speak over what came next
    setBusy(false);
    announce(`${pal.name}: ${reply}`, { assertive: crisis });
    if (!crisis) input.current?.focus();
  };

  const clear = async () => {
    clearLocalChat();
    let line = "Cleared.";
    try {
      await clearPalChat();
    } catch {
      line = "Cleared on this device. The server’s copy goes when it can be reached.";
    }
    if (!here.current) return;
    setClearing(line);
    input.current?.focus();
  };

  const shown = chat.slice(-CHAT_SHOWN);
  return (
    <div className={styles.talk}>
      {shown.length ? (
        <ol ref={list} className={styles.messages} aria-label={`Chat with ${pal.name}`}>
          {shown.map((m) => (
            <li key={m.id} data-mine={m.role === "user" || undefined}>
              {/* (server text is shown as text, never as HTML) */}
              <p>
                <span className="np-sr-only">{m.role === "user" ? "You" : pal.name}: </span>
                {m.text}
              </p>
              {m.crisis ? (
                <div className={styles.crisis}>
                  <button type="button" className={styles.calm} onClick={openCalm}>
                    <LeafIcon />
                    Open the calming steps
                  </button>
                  <HelpLines level={2} />
                </div>
              ) : null}
            </li>
          ))}
        </ol>
      ) : (
        <p>{palSay(pal, "talk")}</p>
      )}
      {busy ? <p className="np-muted">{pal.name} is thinking…</p> : null}
      <form className={styles.composer} onSubmit={send}>
        <input
          ref={input}
          id={`${id}-message`}
          className="np-input"
          type="text"
          autoComplete="off"
          aria-label={`Message to ${pal.name}`}
          placeholder={`Write to ${pal.name}`}
          maxLength={MESSAGE_MAX_CHARS}
          value={draft}
          onChange={(e) => setDraft(e.target.value)}
        />
        <button type="submit" className="np-btn" aria-label="Send" aria-disabled={!draft.trim() || busy || undefined}>
          <SendIcon />
        </button>
      </form>
      <p className="np-help">
        Your message and today’s plan go to your server’s AI. One that sounds like a crisis stays here, and {pal.name} answers it himself. That check can miss things.
      </p>
      {clearing && clearing !== "ask" ? <p role="status">{clearing}</p> : null}
      {chat.length ? (
        <div className={styles.actions}>
          {clearing === "ask" ? (
            <>
              <button type="button" className="np-btn np-btn--ghost np-btn--small" onClick={() => void clear()}>
                Clear all of it
              </button>
              <button type="button" className="np-btn np-btn--quiet np-btn--small" onClick={() => setClearing(null)}>
                Keep it
              </button>
            </>
          ) : (
            <button type="button" className="np-btn np-btn--quiet np-btn--small" onClick={() => setClearing("ask")}>
              Clear the chat
            </button>
          )}
        </div>
      ) : null}
    </div>
  );
}
