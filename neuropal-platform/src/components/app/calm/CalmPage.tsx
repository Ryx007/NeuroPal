"use client";
// The calming steps at their own address (/app/calm/).
import { useRouter } from "next/navigation";
import { previousAppPath, ROUTES } from "../common/appNav";
import { CalmView } from "./CalmView";

export function CalmPage() {
  const router = useRouter();
  // Back to where the person was, or Home after opening this page directly.
  return <CalmView onDone={() => (previousAppPath() ? router.back() : router.push(ROUTES.home))} />;
}
