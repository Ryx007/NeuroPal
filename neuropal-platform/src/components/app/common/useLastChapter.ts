"use client";
// The chapter someone stopped in, for "Continue reading": kept on this device
// with the place (the server only knows the number of a word).
import { useEffect, useState } from "react";
import { savedPlace } from "@/lib/neuropal/offline";

export function useLastChapter(id: string | null): string {
  const [found, setFound] = useState<{ id: string; chapter: string } | null>(null);
  useEffect(() => {
    if (!id) return;
    let alive = true;
    void savedPlace(id).then((p) => alive && setFound({ id, chapter: p?.chapter ?? "" }));
    return () => {
      alive = false;
    };
  }, [id]);
  return found && found.id === id ? found.chapter : "";
}
