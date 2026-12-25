"use client";
// Who is signed in, to which server — for React components.
import { useLayoutEffect, useSyncExternalStore } from "react";
import { apiBaseStore, sessionKept, sessionStore, type PublicUser } from "@/lib/api";
import { useHydrated, useStored } from "@/lib/store";
import { claimLocalData, noticeStore, type SessionNotice } from "./localData";
import { accountKey, ownerStore } from "./owner";

export interface AppSessionState {
  /** false until the browser has read storage (render a quiet placeholder meanwhile). */
  ready: boolean;
  base: string;
  signedIn: boolean;
  user: PublicUser | null;
  /** owner.ts `accountKey` of the signed-in account (null when signed out). */
  account: string | null;
  /** The session is kept on this device ("Keep me signed in"), not just this tab. */
  kept: boolean;
  /** A single-user (LOCAL_MODE) server: nothing to sign out of there. */
  local: boolean;
}

export function useAppSession(): AppSessionState {
  const ready = useHydrated();
  const base = useStored(apiBaseStore);
  const session = useStored(sessionStore);
  const valid = !!session && session.base === base;
  return {
    ready,
    base,
    signedIn: valid,
    user: valid ? session.user : null,
    account: valid ? accountKey(session) : null,
    kept: valid && sessionKept(),
    local: valid && Boolean(session.local),
  };
}

/** May this tab show the signed-in account's personal things? Not before they are that account's (then: before paint). */
export function useLocalData(account: string | null): boolean {
  const owner = useStored(ownerStore);
  useLayoutEffect(() => {
    if (account) claimLocalData(account);
  }, [account, owner]);
  return !account || owner === account;
}

/** How the last session ended here (for the sign-in screen), until the next one starts. */
export function useSessionNotice(): SessionNotice | null {
  return useSyncExternalStore(noticeStore.subscribe, noticeStore.get, noticeStore.getServer);
}

/** The name Home greets with: the account's name, else nothing. */
export function displayName(user: PublicUser | null): string {
  const n = (user?.name || user?.displayName || "").trim();
  return n.split(/\s+/)[0] || "";
}
