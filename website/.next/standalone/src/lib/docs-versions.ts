/**
 * Client-safe version constants for the mjdi documentation website.
 *
 * This module must stay free of node imports (fs, path) so client
 * components can import it. Server-side document access lives in
 * `src/lib/docs-server.ts`.
 */

export interface DocVersionInfo {
  /** Version string, e.g. "0.6.0". Also used verbatim in URLs. */
  version: string;
  /** "latest" is served live from the repository; "archived" is a frozen snapshot. */
  status: "latest" | "archived";
  /** Release date (YYYY-MM-DD). */
  released: string;
  /** Release title as used in the changelog. */
  title: string;
}

/**
 * Every documentation version the website serves, newest first.
 *
 * - The **latest** version is rendered straight from the repository's
 *   `mjdi/docs/*.md` at request time (no copied content, can never drift).
 * - **Archived** versions are frozen snapshots of the release zip,
 *   extracted to `website/content/docs/<version>/` by
 *   `scripts/snapshot_archived_docs.py`, and never change.
 */
export const DOC_VERSIONS: DocVersionInfo[] = [
    {
    version: "0.10.0",
    status: "latest",
    released: "2026-11-24",
    title: "P2: advanced capabilities and ecosystem expansion",
  },
  {
    version: "0.9.0",
    status: "archived",
    released: "2026-11-21",
    title: "P0 hardening: trust, correctness, and release readiness",
  },
  {
    version: "0.8.0",
    status: "archived",
    released: "2026-11-20",
    title: "P1 enhancements: graph intelligence, guards, observability",
  },
  {
    version: "0.7.0",
    status: "archived",
    released: "2026-11-20",
    title: "Injectable lifecycle hooks",
  },
  {
    version: "0.6.0",
    status: "archived",
    released: "2026-11-19",
    title: "Linear services",
  },
  {
    version: "0.5.0",
    status: "archived",
    released: "2026-11-19",
    title: "Documentation website and MCP endpoint",
  },
  {
    version: "0.4.0",
    status: "archived",
    released: "2026-11-19",
    title: "Third-party structures",
  },
];

export const LATEST_DOC_VERSION = DOC_VERSIONS[0].version;
export const MJDI_VERSION = LATEST_DOC_VERSION;
export const MOJO_VERSION = "1.2.0";

/** True when the string is an exact documentation version ("0.7.0", "0.4.0"). */
export function isKnownVersion(version: string): boolean {
  return DOC_VERSIONS.some((entry) => entry.version === version);
}

export function getVersionInfo(version: string): DocVersionInfo | null {
  return DOC_VERSIONS.find((entry) => entry.version === version) ?? null;
}

/** Site path for a versioned docs page; the overview omits the slug. */
export function versionedDocsPath(version: string, slug?: string): string {
  if (!slug || slug === "index") return `/docs/${version}`;
  return `/docs/${version}/${slug}`;
}

/** Raw-markdown endpoint path for a versioned docs page. */
export function rawDocsPath(version: string, slug: string): string {
  return `/api/docs/${version}/${slug}.md`;
}

/**
 * Base path baked at build time. Static hosts that serve the site under a
 * sub-path (GitHub Pages: /<repo>/) set NEXT_PUBLIC_BASE_PATH during the
 * Pages build; server deployments leave it empty.
 */
export const SITE_BASE_PATH = process.env.NEXT_PUBLIC_BASE_PATH ?? "";

/**
 * Static file holding the raw markdown of a versioned docs page, generated
 * by `scripts/build-pages.mjs` for the GitHub Pages export (where the
 * server-side /api/docs routes do not exist).
 */
export function staticRawPath(version: string, slug: string): string {
  return `${SITE_BASE_PATH}/api-data/${version}/${slug}.md`;
}

/** True when the site was built for a static host (no server endpoints). */
export const STATIC_ONLY = process.env.NEXT_PUBLIC_STATIC_ONLY === "1";
