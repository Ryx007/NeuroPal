import type { Metadata } from "next";
import Link from "next/link";
import { SiteChrome } from "@/components/SiteChrome";

export const metadata: Metadata = {
  title: "Page not found",
};

export default function NotFound() {
  return (
    <SiteChrome>
      <div className="np-container np-page">
        <div className="np-section-head">
          <h1 className="np-title np-page-title">Nothing here</h1>
          <p className="np-lead">This page doesn’t exist, or it has moved. Nothing is broken on your side.</p>
          <p>
            <Link href="/" className="np-btn">
              Go to the home page
            </Link>
          </p>
        </div>
      </div>
    </SiteChrome>
  );
}
