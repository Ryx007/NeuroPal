import type { Metadata } from "next";
import { CalmPage } from "@/components/app/calm/CalmPage";

export const metadata: Metadata = { title: "Calming steps" };

export default function Page() {
  return <CalmPage />;
}
