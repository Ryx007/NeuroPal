"use client";
// Everything that can be done with one document: the ⋯ of its card, or a
// press and hold on it.
import Link from "next/link";
import { useEffect, useRef, type KeyboardEvent } from "react";
import { ChatIcon, CheckIcon, EditIcon, TrashIcon } from "@/components/app/common/icons";
import { offlineOn } from "@/lib/neuropal/offline";
import type { DocFacts } from "@/lib/neuropal/reader/docFacts";
import { readerHref } from "../common/appNav";
import { usePopover } from "../common/usePopover";
import { DocIcon, InfoIcon, ListenIcon, MoreIcon, SaveIcon } from "../reader/icons";
import styles from "./library.module.css";

export type DocAction = "details" | "rename" | "finished" | "keep" | "delete";

export function DocMenu({ facts, saved, openSignal, onAction }: { facts: DocFacts; saved: boolean; openSignal: number; onAction: (a: DocAction) => void }) {
  const panel = useRef<HTMLUListElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const [open, setOpen] = usePopover(panel, trigger);
  // A press and hold on the card opens it too.
  const seen = useRef(openSignal);
  useEffect(() => {
    if (openSignal === seen.current) return;
    seen.current = openSignal;
    setOpen(true);
  }, [openSignal, setOpen]);
  useEffect(() => {
    if (!open) return;
    const el = panel.current;
    el?.querySelector<HTMLElement>("a, button")?.focus({ preventScroll: true });
    el?.scrollIntoView({ block: "nearest" });
  }, [open]);

  const onKey = (e: KeyboardEvent) => {
    const items = [...(panel.current?.querySelectorAll<HTMLElement>("a, button") ?? [])];
    const i = items.indexOf(document.activeElement as HTMLElement);
    const to = { ArrowDown: i + 1, ArrowUp: i - 1, Home: 0, End: items.length - 1 }[e.key];
    if (to === undefined) return;
    e.preventDefault();
    items[(to + items.length) % items.length]?.focus();
  };
  const act = (a: DocAction) => {
    // A dialog hands the focus back to what had it: this button.
    trigger.current?.focus({ preventScroll: true });
    setOpen(false);
    onAction(a);
  };
  const readable = !facts.failed;
  return (
    <div className={styles.menuWrap}>
      <button ref={trigger} type="button" className="np-icon-btn" aria-haspopup="true" aria-expanded={open} aria-label={`More for “${facts.title}”`} onClick={() => setOpen(!open)}>
        <MoreIcon />
      </button>
      {open ? (
        <ul ref={panel} className={styles.menu} onKeyDown={onKey}>
          {readable ? (
            <>
              <li>
                <Link href={readerHref(facts.id)}>
                  <DocIcon />
                  Open
                </Link>
              </li>
              <li>
                <Link href={readerHref(facts.id, "listen")}>
                  <ListenIcon />
                  Listen
                </Link>
              </li>
              {facts.preparing ? null : (
                <li>
                  <Link href={readerHref(facts.id, "ask")}>
                    <ChatIcon />
                    Ask about it
                  </Link>
                </li>
              )}
            </>
          ) : null}
          <li>
            <button type="button" onClick={() => act("details")}>
              <InfoIcon />
              Details
            </button>
          </li>
          <li>
            <button type="button" onClick={() => act("rename")}>
              <EditIcon />
              Rename
            </button>
          </li>
          {readable ? (
            <li>
              <button type="button" onClick={() => act("finished")}>
                <CheckIcon />
                {facts.finished ? "Mark as unread" : "Mark as finished"}
              </button>
            </li>
          ) : null}
          {readable && !facts.preparing && offlineOn() ? (
            <li>
              <button type="button" onClick={() => act("keep")}>
                <SaveIcon />
                {saved ? "Remove from this device" : "Keep on this device"}
              </button>
            </li>
          ) : null}
          <li>
            <button type="button" onClick={() => act("delete")}>
              <TrashIcon />
              Delete
            </button>
          </li>
        </ul>
      ) : null}
    </div>
  );
}
