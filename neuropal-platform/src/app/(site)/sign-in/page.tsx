import type { Metadata } from "next";
import Link from "next/link";
import { Forward } from "./Forward";

export const metadata: Metadata = { title: "Sign in" };

// The app has the one sign-in. This address stays for old links.
export default function SignInPage() {
  return (
    <div className="np-container np-page">
      <h1 className="np-title">Sign in</h1>
      <p>
        <Link href="/app/" className="np-btn">
          Go to NeuroPal
        </Link>
      </p>
      <Forward />
    </div>
  );
}
