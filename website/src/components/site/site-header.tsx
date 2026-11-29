"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { Flame, TerminalSquare } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { DocSearchDialog } from "@/components/site/doc-search-dialog";
import { MobileNav } from "@/components/site/mobile-nav";
import { ThemeToggle } from "@/components/site/theme-toggle";
import { LATEST_DOC_VERSION, MJDI_VERSION } from "@/lib/docs-versions";

const NAV_LINKS = [
  { href: "/docs", label: "Docs" },
  { href: `/docs/${LATEST_DOC_VERSION}/getting-started`, label: "Get started" },
  { href: `/docs/${LATEST_DOC_VERSION}/api-reference`, label: "API" },
];

/**
 * Sticky site header: brand, primary navigation, global docs search and the
 * theme toggle.
 */
export function SiteHeader() {
  const pathname = usePathname();

  return (
    <header className="border-border bg-background/80 supports-[backdrop-filter]:bg-background/60 sticky top-0 z-40 w-full border-b backdrop-blur">
      <div className="mx-auto flex h-14 max-w-7xl items-center gap-2 px-4 sm:gap-4 sm:px-6">
        <MobileNav links={NAV_LINKS} />
        <Link href="/" className="flex items-center gap-2" aria-label="mjdi home">
          <span className="flex size-8 items-center justify-center rounded-lg bg-orange-500/15 text-orange-600 dark:text-orange-400">
            <Flame className="size-5" />
          </span>
          <span className="text-lg font-bold tracking-tight">mjdi</span>
          <Badge
            variant="secondary"
            className="hidden font-mono text-[10px] sm:inline-flex"
          >
            v{MJDI_VERSION}
          </Badge>
        </Link>
        <nav aria-label="Main" className="hidden items-center gap-1 md:flex">
          {NAV_LINKS.map((link) => (
            <Button
              key={link.href}
              asChild
              variant="ghost"
              size="sm"
              className={
                pathname === link.href || pathname.startsWith(`${link.href}/`)
                  ? "text-foreground"
                  : "text-muted-foreground"
              }
            >
              <Link href={link.href}>{link.label}</Link>
            </Button>
          ))}
          <Button asChild variant="ghost" size="sm" className="text-muted-foreground">
            <a href="/api/mcp" className="flex items-center gap-1.5">
              <TerminalSquare className="size-4" />
              MCP
            </a>
          </Button>
        </nav>
        <div className="ml-auto flex items-center gap-2">
          <DocSearchDialog />
          <ThemeToggle />
        </div>
      </div>
    </header>
  );
}
