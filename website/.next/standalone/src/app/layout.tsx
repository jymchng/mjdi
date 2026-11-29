import type { Metadata } from "next";
import { Geist, Geist_Mono } from "next/font/google";
import "./globals.css";
import { Providers } from "@/components/providers";
import { SiteHeader } from "@/components/site/site-header";

const geistSans = Geist({
  variable: "--font-geist-sans",
  subsets: ["latin"],
});

const geistMono = Geist_Mono({
  variable: "--font-geist-mono",
  subsets: ["latin"],
});

export const metadata: Metadata = {
  title: {
    default: "mjdi — Compile-time-first dependency injection for Mojo",
    template: "%s · mjdi",
  },
  description:
    "mjdi is a compile-time-first dependency injection library for Mojo: type-declared dependencies, compile-time registered providers, compile-time validated dependency graphs, and runtime resolution.",
  keywords: ["mjdi", "Mojo", "dependency injection", "compile-time", "DI", "modular"],
  authors: [{ name: "mjdi contributors" }],
  openGraph: {
    title: "mjdi — Compile-time-first dependency injection for Mojo",
    description:
      "Type-declared dependencies, compile-time registered providers, compile-time validated dependency graphs, runtime resolution.",
    type: "website",
  },
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="en" suppressHydrationWarning>
      <body
        className={`${geistSans.variable} ${geistMono.variable} bg-background text-foreground antialiased`}
      >
        <Providers>
          <div className="flex min-h-screen flex-col">
            <SiteHeader />
            <main className="flex-1">{children}</main>
            <footer className="border-border mt-auto border-t py-6">
              <div className="text-muted-foreground mx-auto max-w-7xl px-4 text-sm sm:px-6">
                <p>
                  mjdi — compile-time-first dependency injection for Mojo. The
                  documentation is served straight from the repository{" "}
                  <code className="bg-muted rounded px-1 py-0.5 text-xs">
                    mjdi/docs/
                  </code>{" "}
                  markdown; AI agents can consume it via the{" "}
                  <a className="underline underline-offset-4" href="/api/mcp">
                    /api/mcp
                  </a>{" "}
                  MCP endpoint.
                </p>
              </div>
            </footer>
          </div>
        </Providers>
      </body>
    </html>
  );
}
