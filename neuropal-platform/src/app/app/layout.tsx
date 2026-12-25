import type { Metadata } from "next";
import type { ReactNode } from "react";
import { AppShell } from "@/components/app/AppShell";
import { withBase } from "@/lib/basePath";
import { contentPolicy } from "../../../scripts/csp.mjs";

export const metadata: Metadata = {
  title: { default: "NeuroPal", template: "%s · NeuroPal" },
  // The app is personal: never indexed.
  robots: { index: false, follow: false },
  manifest: withBase("/manifest.webmanifest"),
  appleWebApp: { capable: true, title: "NeuroPal", statusBarStyle: "default" },
  icons: { apple: withBase("/icons/apple-touch-icon.png") },
};

export default function AppLayout({ children }: { children: ReactNode }) {
  return (
    <>
      {/* For hosts that can't send headers; scripts/serve.mjs sends the same.
          (React moves a <meta> into <head>.) */}
      <meta httpEquiv="Content-Security-Policy" content={contentPolicy(process.env.NEXT_PUBLIC_API_BASE_URL)} />
      <AppShell>{children}</AppShell>
    </>
  );
}
