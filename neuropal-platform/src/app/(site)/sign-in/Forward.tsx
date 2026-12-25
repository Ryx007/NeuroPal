"use client";
import { useRouter } from "next/navigation";
import { useEffect } from "react";

export function Forward() {
  const router = useRouter();
  useEffect(() => router.replace("/app/"), [router]);
  return null;
}
