import type { Metadata } from "next";
import Link from "next/link";
import styles from "./privacy.module.css";

export const metadata: Metadata = {
  title: "Privacy",
  description: "What NeuroPal keeps, where it is, how to get rid of it, and the rules that don’t change.",
};

export default function PrivacyPage() {
  return (
    <div className={`np-container np-page ${styles.page}`}>
      <h1 className="np-title np-page-title">Privacy, in plain words</h1>

      <section aria-labelledby="rules-title">
        <h2 id="rules-title" className="np-title">
          What doesn’t change
        </h2>
        <ul className={styles.list}>
          <li>No ads, ever.</li>
          <li>Nothing about you is sold or shared: not your documents, not your notes, not how you feel.</li>
          <li>Your data is never used to train a model. AI services are only used on terms that rule it out.</li>
          <li>Nobody can pay to be shown first, in anything NeuroPal ever lists.</li>
        </ul>
      </section>

      <section aria-labelledby="server-title">
        <h2 id="server-title" className="np-title">
          On the server
        </h2>
        <p>With an account, this is kept on the NeuroPal server you sign in to, or on your own if you run one:</p>
        <ul className={styles.list}>
          <li>your documents, where you are in them, your highlights, notes and bookmarks,</li>
          <li>what you ask about a document, and your chat with Pal until you clear it,</li>
          <li>your day (check-ins, anchors, the minimum day, the brain dump), unless you switch its sync off,</li>
          <li>your look and Pal’s name, and your email with a scrambled form of your password.</li>
        </ul>
        <p>
          When you ask something, your question and the parts of the document it needs go to the AI service that server uses. Reading aloud happens on
          your device.
        </p>
      </section>

      <section aria-labelledby="browser-title">
        <h2 id="browser-title" className="np-title">
          In this browser
        </h2>
        <ul className={styles.list}>
          <li>Your look, the settings for reading, and what you chose in a lesson.</li>
          <li>Your sign-in: for this tab, or until you sign out if you said to stay signed in. Never your password.</li>
          <li>If you stay signed in: the documents you opened last, so that they open without a connection. Settings can switch that off.</li>
          <li>The app itself, so that it opens without a connection.</li>
        </ul>
        <p>There are no cookies, no trackers and no statistics, and nothing on this site comes from anywhere else, not even the fonts.</p>
      </section>

      <section aria-labelledby="away-title">
        <h2 id="away-title" className="np-title">
          Getting rid of it
        </h2>
        <p>
          Signing out clears your day, your chat and your documents from this browser. Deleting a document removes it from the server. Deleting your
          account, in <Link href="/app/settings/#account">Settings</Link>, removes everything at once and for good.
        </p>
      </section>
    </div>
  );
}
