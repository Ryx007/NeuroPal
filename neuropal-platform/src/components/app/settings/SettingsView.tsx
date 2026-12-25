"use client";
// Settings: a list of topics, each with its present value. On a phone a topic
// opens its own page; from 900 px it stands beside the list. The topic is in
// the address (#pal), so that other pages can lead straight to one and Back
// returns to the list. Everything is saved as it is changed.
import { useEffect, useRef, useSyncExternalStore, type ReactNode } from "react";
import { useAppearance } from "@/components/AppearanceProvider";
import { cap, matchPreset } from "@/lib/appearance";
import { hostOf } from "@/lib/api";
import { dayStore } from "@/lib/neuropal/day";
import { normalizePal } from "@/lib/neuropal/look";
import { usePrefs } from "@/lib/neuropal/prefs";
import { useAppSession } from "@/lib/neuropal/session";
import { useMedia, useStored } from "@/lib/store";
import { ArrowLeftIcon, ChevronRightIcon } from "../common/icons";
import { AccountTopic } from "./AccountTopic";
import { AdvancedTopic } from "./AdvancedTopic";
import { LookTopic } from "./LookTopic";
import { PalTopic } from "./PalTopic";
import { DayTopic, KeyboardTopic, PrivacyTopic } from "./SmallTopics";
import { VoiceTopic } from "./VoiceTopic";
import styles from "./settings.module.css";

type TopicId = "look" | "voice" | "pal" | "day" | "keyboard" | "account" | "advanced" | "privacy";

const TOPICS: { id: TopicId; title: string; content: ReactNode }[] = [
  { id: "look", title: "Look", content: <LookTopic /> },
  { id: "voice", title: "Reading aloud", content: <VoiceTopic /> },
  { id: "pal", title: "Pal", content: <PalTopic /> },
  { id: "day", title: "Your day", content: <DayTopic /> },
  { id: "keyboard", title: "Keyboard", content: <KeyboardTopic /> },
  { id: "account", title: "Account", content: <AccountTopic /> },
  { id: "advanced", title: "Advanced", content: <AdvancedTopic /> },
  { id: "privacy", title: "Privacy", content: <PrivacyTopic /> },
];

const hash = {
  subscribe(l: () => void) {
    window.addEventListener("hashchange", l);
    window.addEventListener("popstate", l);
    // (a link from another page puts its #topic in place just after this mounts)
    const t = window.setTimeout(l, 0);
    return () => {
      window.removeEventListener("hashchange", l);
      window.removeEventListener("popstate", l);
      window.clearTimeout(t);
    };
  },
  get: () => window.location.hash.slice(1),
  getServer: () => "",
};

function useValues(): Partial<Record<TopicId, string>> {
  const { appearance } = useAppearance();
  const { user, base, local } = useAppSession();
  const { wordsPerMinute, shortcuts } = usePrefs();
  const { enabled } = useStored(dayStore).sync;
  return {
    look: appearance.skin === "signal" ? `Signal, ${matchPreset(appearance.signal) ?? appearance.signal.base}` : `Classic, ${cap(appearance.classic.theme)}`,
    voice: `${wordsPerMinute} words/min`,
    pal: normalizePal(appearance.pal).name,
    day: enabled ? "On all your devices" : "Only here",
    keyboard: shortcuts ? "On" : "Off",
    account: local ? "One person" : (user?.email ?? ""),
    advanced: hostOf(base),
  };
}

export function SettingsView() {
  const wide = useMedia("(min-width: 56.25em)");
  const asked = useSyncExternalStore(hash.subscribe, hash.get, hash.getServer);
  const values = useValues();
  const chosen = TOPICS.find((t) => t.id === asked) ?? null;
  const topic = chosen ?? (wide ? TOPICS[0] : null);

  // A topic was opened: its title is where reading goes on.
  const title = useRef<HTMLHeadingElement>(null);
  const before = useRef(asked);
  useEffect(() => {
    if (before.current === asked) return;
    before.current = asked;
    title.current?.focus();
  }, [asked]);

  const list = (
    <nav aria-label="Settings">
      <ul className={styles.topics}>
        {TOPICS.map((t) => (
          <li key={t.id}>
            <a href={`#${t.id}`} aria-current={topic?.id === t.id ? "page" : undefined}>
              <span className={styles.topicName}>{t.title}</span>
              {values[t.id] ? <span className={styles.topicValue}>{values[t.id]}</span> : null}
              {wide ? null : <ChevronRightIcon />}
            </a>
          </li>
        ))}
      </ul>
    </nav>
  );

  if (!wide) {
    return topic ? (
      <div className={styles.page}>
        <header className={styles.topicHead}>
          <a href="#all" className="np-icon-btn" aria-label="All settings" title="All settings">
            <ArrowLeftIcon />
          </a>
          <h1 ref={title} tabIndex={-1} className="np-title">
            {topic.title}
          </h1>
        </header>
        <div className={styles.body}>{topic.content}</div>
      </div>
    ) : (
      <div className={styles.page}>
        <h1 ref={title} tabIndex={-1} className="np-title">
          Settings
        </h1>
        {list}
      </div>
    );
  }
  return (
    <div className={styles.page} data-wide>
      <h1 className="np-title">Settings</h1>
      <div className={styles.beside}>
        {list}
        {topic ? (
          <section aria-labelledby="settings-topic">
            <h2 ref={title} id="settings-topic" tabIndex={-1} className="np-heading">
              {topic.title}
            </h2>
            <div className={styles.body}>{topic.content}</div>
          </section>
        ) : null}
      </div>
    </div>
  );
}
