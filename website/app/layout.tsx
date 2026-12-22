import type { Metadata, Viewport } from "next";
import { Bricolage_Grotesque, Figtree } from "next/font/google";
import "./globals.css";

// Share images need a full URL. Vercel sets this variable at build time.
const host = process.env.VERCEL_PROJECT_PRODUCTION_URL;

const display = Bricolage_Grotesque({
  variable: "--font-display",
  subsets: ["latin"],
  axes: ["opsz", "wdth"],
});

const body = Figtree({
  variable: "--font-body",
  subsets: ["latin"],
});

export const metadata: Metadata = {
  metadataBase: new URL(host ? `https://${host}` : "http://localhost:3100"),
  title: "Valey: the offline vault for your cards, banks and proofs",
  description:
    "An offline vault for cards, bank details and proof documents: camera scanning, expiry reminders, one-file encrypted backup. No account. Android 11 or newer.",
  openGraph: {
    title: "Valey: the offline vault for your cards, banks and proofs",
    description:
      "Your cards, bank details and proof documents on your phone, encrypted. No account, works offline.",
    type: "website",
    images: "/og.jpg",
  },
};

export const viewport: Viewport = {
  themeColor: "#090D16",
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en" className={`${display.variable} ${body.variable}`}>
      <body>{children}</body>
    </html>
  );
}
