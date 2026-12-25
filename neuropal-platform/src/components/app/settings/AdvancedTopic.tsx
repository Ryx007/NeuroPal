"use client";
// The rare things: which server this is, and what is kept on this device for
// opening without a connection.
import { useEffect, useState } from "react";
import { hostOf } from "@/lib/api";
import { clearSaved, savedSize } from "@/lib/neuropal/offline";
import { setPrefs, usePrefs } from "@/lib/neuropal/prefs";
import { useAppSession } from "@/lib/neuropal/session";
import { announce } from "../common/announce";
import { SignOut } from "./SignOut";
import { SwitchRow } from "./SwitchRow";
import styles from "./settings.module.css";

const megabytes = (bytes: number) => (bytes < 1e6 ? "under 1 MB" : `${Math.round(bytes / 1e6)} MB`);

export function AdvancedTopic() {
  const { base, kept } = useAppSession();
  const { keepDocuments } = usePrefs();
  const [saved, setSaved] = useState<{ documents: number; bytes: number } | null>(null);
  useEffect(() => {
    let here = true;
    void savedSize().then((s) => here && setSaved(s));
    return () => {
      here = false;
    };
  }, [keepDocuments]);

  return (
    <>
      <div>
        <h3>Server</h3>
        <p className={styles.address}>{hostOf(base)}</p>
        <SignOut className={`np-btn np-btn--ghost ${styles.after}`}>Sign out to use another</SignOut>
      </div>
      <SwitchRow
        label="Keep documents on this device"
        help={kept ? "The last 20 you opened, up to 200 MB. They open without a connection. Turn it off on a computer you share." : "Only with “Keep me signed in on this device”, under Account."}
        checked={kept && keepDocuments}
        disabled={!kept}
        onChange={(v) => {
          setPrefs({ keepDocuments: v });
          if (!v) void clearSaved();
        }}
      />
      {saved?.documents ? (
        <div>
          <p>
            {saved.documents} {saved.documents === 1 ? "document is" : "documents are"} kept here, {megabytes(saved.bytes)}.
          </p>
          <button
            type="button"
            className={`np-btn np-btn--ghost ${styles.after}`}
            onClick={async () => {
              await clearSaved();
              setSaved({ documents: 0, bytes: 0 });
              announce("Removed from this device. They are still on your server.");
            }}
          >
            Remove them from this device
          </button>
        </div>
      ) : null}
    </>
  );
}
