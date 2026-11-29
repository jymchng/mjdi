/**
 * Server-only module: reads repository markdown from disk with node fs.
 * Never import this from a client component.
 */

import fs from "fs";
import path from "path";
import {
  DOC_VERSIONS,
  getVersionInfo,
  LATEST_DOC_VERSION,
  isKnownVersion,
  type DocVersionInfo,
} from "@/lib/docs-versions";

export {
  DOC_VERSIONS,
  LATEST_DOC_VERSION,
  MJDI_VERSION,
  MOJO_VERSION,
} from "@/lib/docs-versions";
export type { DocVersionInfo } from "@/lib/docs-versions";

/**
 * Server-side library that reads the mjdi documentation sets straight from
 * disk:
 *
 * - The **latest** version renders `mjdi/docs/*.md` at request time — the
 *   markdown files next to the library are the single source of truth, so
 *   the site can never drift from the repository.
 * - **Archived** versions render frozen snapshots extracted from the
 *   release zips into `website/content/docs/<version>/` by
 *   `scripts/snapshot_archived_docs.py`. They never change.
 *
 * Every accessor is version-aware: `/docs/<version>/<slug>` shows exactly
 * the documents that shipped with that release.
 */

const DOCS_ROOT_CANDIDATES = [
  path.join(process.cwd(), "..", "docs"),
  // Bundled deployments (Docker image, Netlify) copy the repository's docs
  // into the app directory; the paths are declared in
  // `outputFileTracingIncludes` so they ship inside the traced bundle.
  path.join(process.cwd(), "repo-docs"),
  path.join(process.cwd(), "content", "docs"),
];

const EXAMPLES_ROOT_CANDIDATES = [
  path.join(process.cwd(), "..", "examples"),
  path.join(process.cwd(), "repo-examples"),
  path.join(process.cwd(), "content", "examples"),
];

function firstExisting(candidate: string[]): string {
  for (const dir of candidate) {
    if (fs.existsSync(dir) && fs.statSync(dir).isDirectory()) {
      return dir;
    }
  }
  return candidate[0];
}

export const DOCS_ROOT = firstExisting(DOCS_ROOT_CANDIDATES);
export const EXAMPLES_ROOT = firstExisting(EXAMPLES_ROOT_CANDIDATES);

// ---------------------------------------------------------------------------
// Version resolution
// ---------------------------------------------------------------------------

/**
 * Resolve a version URL segment to a concrete version string.
 * Accepts an exact version ("0.5.0") or the "latest" alias.
 * Returns null for unknown versions.
 */
export function resolveVersion(input: string | undefined): string | null {
  const value = (input ?? LATEST_DOC_VERSION).trim();
  if (value === "latest") return LATEST_DOC_VERSION;
  return isKnownVersion(value) ? value : null;
}

/** Metadata for a concrete version string (must already be resolved). */
export function versionInfoOf(version: string): DocVersionInfo | null {
  if (version === LATEST_DOC_VERSION) return DOC_VERSIONS[0] ?? null;
  return getVersionInfo(version);
}

// ---------------------------------------------------------------------------
// Navigation map
// ---------------------------------------------------------------------------

export interface DocHeading {
  id: string;
  text: string;
  level: 2 | 3;
}

export interface DocMeta {
  slug: string;
  title: string;
  description: string;
  headings: DocHeading[];
}

export interface DocSection {
  name: string;
  docs: DocMeta[];
}

/**
 * The documentation map for the latest version. Order controls the sidebar,
 * the docs overview and the prev/next navigation. Keep in sync with
 * mjdi/docs/index.md.
 */
export const DOCS_NAV: DocSection[] = [
  {
    name: "Start here",
    docs: [
      { slug: "index", title: "Documentation overview" },
      { slug: "getting-started", title: "Getting started" },
      { slug: "tutorial", title: "Tutorial" },
      { slug: "core-concepts", title: "Core concepts" },
      { slug: "playground", title: "Playground" },
    ],
  },
  {
    name: "Everyday use",
    docs: [
      { slug: "usage", title: "Usage guide" },
      { slug: "providers", title: "Providers" },
      { slug: "third-party", title: "Third-party types" },
      { slug: "dependency-declaration", title: "Dependency declaration" },
      { slug: "linear-services", title: "Linear services" },
      { slug: "linear-patterns", title: "Linear resource patterns" },
      { slug: "injectable", title: "Injectable" },
      { slug: "lifecycle", title: "Lifecycle hooks" },
      { slug: "runtime-validation", title: "Runtime validation" },
      { slug: "registry-overrides", title: "Registry overrides" },
      { slug: "scope-guard", title: "Scope guard" },
      { slug: "container-guard", title: "Container guard" },
      { slug: "patterns", title: "Patterns and best practices" },
      { slug: "faq", title: "FAQ" },
    ],
  },
  {
    name: "Scopes and memory",
    docs: [
      { slug: "scopes-and-lifetimes", title: "Scopes and lifetimes" },
      { slug: "ownership-and-memory", title: "Ownership and memory" },
    ],
  },
  {
    name: "Correctness",
    docs: [
      { slug: "compile-time-validation", title: "Compile-time validation" },
      { slug: "diagnostics", title: "Diagnostics" },
      { slug: "reentrancy", title: "Re-entrancy guard" },
      { slug: "construction-ordering", title: "Construction ordering" },
      { slug: "concurrency", title: "Concurrency" },
    ],
  },
  {
    name: "Testing and examples",
    docs: [
      { slug: "testing", title: "Testing mjdi applications" },
      { slug: "examples-guide", title: "Examples guide" },
      { slug: "composition-roots", title: "Composition-root templates" },
    ],
  },
  {
    name: "Graph intelligence and tooling",
    docs: [
      { slug: "graph-export", title: "Graph export" },
      { slug: "graph-visualization", title: "Graph visualization" },
      { slug: "graph-diff", title: "Graph diff" },
      { slug: "explain-resolution", title: "Explain resolution" },
      { slug: "ide-integration", title: "IDE integration" },
    ],
  },
  {
    name: "Trust and readiness (P0)",
    docs: [
      { slug: "release-metadata", title: "Release metadata" },
      { slug: "compiler-compatibility", title: "Compiler compatibility" },
      { slug: "lifecycle-safety-diagnostics", title: "Lifecycle safety diagnostics" },
      { slug: "close-semantics", title: "Close semantics" },
      { slug: "lifecycle-failure-policy", title: "Lifecycle failure policy" },
      { slug: "validation-output-contract", title: "Validation output contract" },
      { slug: "test-inventory", title: "Test inventory" },
      { slug: "runtime-error-reference", title: "Runtime error reference" },
      { slug: "alias-semantics", title: "Alias semantics" },
      { slug: "scope-behavior-matrix", title: "Scope behavior matrix" },
      { slug: "release-checklist", title: "Release checklist" },
      { slug: "migration-notes", title: "Migration notes" },
    ],
  },
  {
    name: "Reference",
    docs: [
      { slug: "api-reference", title: "API reference" },
      { slug: "architecture", title: "Architecture" },
      { slug: "docs-website", title: "Documentation website" },
      { slug: "technical-investigation", title: "Technical investigation" },
      { slug: "release-report-0.10.0", title: "Release report (0.10.0)" },
      { slug: "release-report-0.9.0", title: "Release report (0.9.0)" },
      { slug: "acceptance-criteria", title: "Acceptance criteria" },
      { slug: "known-limitations", title: "Known limitations" },
      { slug: "mcp-server", title: "MCP server" },
      { slug: "changelog", title: "Changelog" },
    ],
  },
  {
    name: "Observability and performance",
    docs: [
      { slug: "lifecycle-tracing", title: "Lifecycle tracing" },
      { slug: "cache-statistics", title: "Cache statistics" },
      { slug: "performance", title: "Performance benchmarks" },
    ],
  },
];

/**
 * The 0.7.0 map: the latest layout minus the seventeen pages introduced
 * in 0.8.0 (the graph-intelligence, guards, observability, and runtime
 * pages). Keep in sync with the snapshot in content/docs/0.7.0/index.md.
 */
const V080_SLUGS = new Set([
  "linear-patterns",
  "runtime-validation",
  "registry-overrides",
  "scope-guard",
  "container-guard",
  "reentrancy",
  "construction-ordering",
  "concurrency",
  "composition-roots",
  "graph-export",
  "graph-visualization",
  "graph-diff",
  "explain-resolution",
  "ide-integration",
  "lifecycle-tracing",
  "cache-statistics",
  "performance",
]);

/**
 * The twelve pages introduced in 0.9.0 (the P0 hardening set). The 0.7.0
 * archive filters both 0.8.0 and 0.9.0 additions; later archives filter
 * their own additions the same way.
 */
const V090_SLUGS = new Set([
  "release-metadata",
  "compiler-compatibility",
  "lifecycle-safety-diagnostics",
  "close-semantics",
  "lifecycle-failure-policy",
  "validation-output-contract",
  "test-inventory",
  "runtime-error-reference",
  "alias-semantics",
  "scope-behavior-matrix",
  "release-checklist",
  "migration-notes",
]);

const DOCS_NAV_070: DocSection[] = DOCS_NAV.map((section) => ({
  ...section,
  docs: section.docs.filter(
    (entry) => !V080_SLUGS.has(entry.slug) && !V090_SLUGS.has(entry.slug)
  ),
})).filter((section) => section.docs.length > 0);

/**
 * The 0.6.0 map: the 0.7.0 layout minus the page introduced in 0.7.0
 * (lifecycle hooks). Keep in sync with the snapshot in
 * content/docs/0.6.0/index.md.
 */
const DOCS_NAV_060: DocSection[] = DOCS_NAV_070.map((section) => ({
  ...section,
  docs: section.docs.filter((entry) => entry.slug !== "lifecycle"),
}));

/**
 * The 0.5.0 map: the 0.6.0 layout minus the pages introduced in 0.6.0
 * (linear services). Keep in sync with the snapshot in
 * content/docs/0.5.0/index.md.
 */
const DOCS_NAV_050: DocSection[] = DOCS_NAV_060.map((section) => ({
  ...section,
  docs: section.docs.filter((entry) => entry.slug !== "linear-services"),
}));

/**
 * The 0.4.0 map: identical sections minus the pages that did not exist in
 * that release (the website itself, the MCP server). Keep in sync with the
 * snapshot in content/docs/0.4.0/index.md.
 */
const DOCS_NAV_040: DocSection[] = [
  {
    name: "Start here",
    docs: [
      { slug: "index", title: "Documentation overview" },
      { slug: "getting-started", title: "Getting started" },
      { slug: "tutorial", title: "Tutorial" },
      { slug: "core-concepts", title: "Core concepts" },
    ],
  },
  {
    name: "Everyday use",
    docs: [
      { slug: "usage", title: "Usage guide" },
      { slug: "providers", title: "Providers" },
      { slug: "third-party", title: "Third-party types" },
      { slug: "dependency-declaration", title: "Dependency declaration" },
      { slug: "injectable", title: "Injectable" },
      { slug: "patterns", title: "Patterns and best practices" },
      { slug: "faq", title: "FAQ" },
    ],
  },
  {
    name: "Scopes and memory",
    docs: [
      { slug: "scopes-and-lifetimes", title: "Scopes and lifetimes" },
      { slug: "ownership-and-memory", title: "Ownership and memory" },
    ],
  },
  {
    name: "Correctness",
    docs: [
      { slug: "compile-time-validation", title: "Compile-time validation" },
      { slug: "diagnostics", title: "Diagnostics" },
      { slug: "reentrancy", title: "Re-entrancy guard" },
      { slug: "construction-ordering", title: "Construction ordering" },
      { slug: "concurrency", title: "Concurrency" },
    ],
  },
  {
    name: "Testing and examples",
    docs: [
      { slug: "testing", title: "Testing mjdi applications" },
      { slug: "examples-guide", title: "Examples guide" },
      { slug: "composition-roots", title: "Composition-root templates" },
    ],
  },
  {
    name: "Reference",
    docs: [
      { slug: "api-reference", title: "API reference" },
      { slug: "architecture", title: "Architecture" },
      { slug: "technical-investigation", title: "Technical investigation" },
      { slug: "acceptance-criteria", title: "Acceptance criteria" },
      { slug: "known-limitations", title: "Known limitations" },
      { slug: "changelog", title: "Changelog" },
    ],
  },
];

/**
 * Nav for the 0.9.0 archive: the pages that existed at that release
 * (the 0.10.0 capability pages are filtered out).
 */
const DOCS_NAV_090: DocSection[] = [
  {
    name: "Start here",
    docs: [
      { slug: "index", title: "Documentation overview" },
      { slug: "getting-started", title: "Getting started" },
      { slug: "tutorial", title: "Tutorial" },
      { slug: "core-concepts", title: "Core concepts" },
    ],
  },
  {
    name: "Everyday use",
    docs: [
      { slug: "usage", title: "Usage guide" },
      { slug: "providers", title: "Providers" },
      { slug: "third-party", title: "Third-party types" },
      { slug: "dependency-declaration", title: "Dependency declaration" },
      { slug: "linear-services", title: "Linear services" },
      { slug: "linear-patterns", title: "Linear resource patterns" },
      { slug: "injectable", title: "Injectable" },
      { slug: "lifecycle", title: "Lifecycle hooks" },
      { slug: "runtime-validation", title: "Runtime validation" },
      { slug: "registry-overrides", title: "Registry overrides" },
      { slug: "scope-guard", title: "Scope guard" },
      { slug: "container-guard", title: "Container guard" },
      { slug: "patterns", title: "Patterns and best practices" },
      { slug: "faq", title: "FAQ" },
    ],
  },
  {
    name: "Scopes and memory",
    docs: [
      { slug: "scopes-and-lifetimes", title: "Scopes and lifetimes" },
      { slug: "ownership-and-memory", title: "Ownership and memory" },
    ],
  },
  {
    name: "Correctness",
    docs: [
      { slug: "compile-time-validation", title: "Compile-time validation" },
      { slug: "diagnostics", title: "Diagnostics" },
      { slug: "reentrancy", title: "Re-entrancy guard" },
      { slug: "construction-ordering", title: "Construction ordering" },
      { slug: "concurrency", title: "Concurrency" },
    ],
  },
  {
    name: "Testing and examples",
    docs: [
      { slug: "testing", title: "Testing mjdi applications" },
      { slug: "examples-guide", title: "Examples guide" },
      { slug: "composition-roots", title: "Composition-root templates" },
    ],
  },
  {
    name: "Graph intelligence and tooling",
    docs: [
      { slug: "graph-export", title: "Graph export" },
      { slug: "graph-visualization", title: "Graph visualization" },
      { slug: "graph-diff", title: "Graph diff" },
      { slug: "explain-resolution", title: "Explain resolution" },
      { slug: "ide-integration", title: "IDE integration" },
    ],
  },
  {
    name: "Trust and readiness (P0)",
    docs: [
      { slug: "release-metadata", title: "Release metadata" },
      { slug: "compiler-compatibility", title: "Compiler compatibility" },
      { slug: "lifecycle-safety-diagnostics", title: "Lifecycle safety diagnostics" },
      { slug: "close-semantics", title: "Close semantics" },
      { slug: "lifecycle-failure-policy", title: "Lifecycle failure policy" },
      { slug: "validation-output-contract", title: "Validation output contract" },
      { slug: "test-inventory", title: "Test inventory" },
      { slug: "runtime-error-reference", title: "Runtime error reference" },
      { slug: "alias-semantics", title: "Alias semantics" },
      { slug: "scope-behavior-matrix", title: "Scope behavior matrix" },
      { slug: "release-checklist", title: "Release checklist" },
      { slug: "migration-notes", title: "Migration notes" },
    ],
  },
  {
    name: "Reference",
    docs: [
      { slug: "api-reference", title: "API reference" },
      { slug: "architecture", title: "Architecture" },
      { slug: "docs-website", title: "Documentation website" },
      { slug: "technical-investigation", title: "Technical investigation" },
      { slug: "release-report-0.9.0", title: "Release report (0.9.0)" },
      { slug: "acceptance-criteria", title: "Acceptance criteria" },
      { slug: "known-limitations", title: "Known limitations" },
      { slug: "mcp-server", title: "MCP server" },
      { slug: "changelog", title: "Changelog" },
    ],
  },
  {
    name: "Observability and performance",
    docs: [
      { slug: "lifecycle-tracing", title: "Lifecycle tracing" },
      { slug: "cache-statistics", title: "Cache statistics" },
      { slug: "performance", title: "Performance benchmarks" },
    ],
  },
];

/**
 * Nav for the 0.8.0 archive: the pages that existed at that release
 * (0.9.0 hardening and 0.10.0 capability pages are filtered out).
 */
const DOCS_NAV_080: DocSection[] = [
  {
    name: "Start here",
    docs: [
      { slug: "index", title: "Documentation overview" },
      { slug: "getting-started", title: "Getting started" },
      { slug: "tutorial", title: "Tutorial" },
      { slug: "core-concepts", title: "Core concepts" },
    ],
  },
  {
    name: "Everyday use",
    docs: [
      { slug: "usage", title: "Usage guide" },
      { slug: "providers", title: "Providers" },
      { slug: "third-party", title: "Third-party types" },
      { slug: "dependency-declaration", title: "Dependency declaration" },
      { slug: "linear-services", title: "Linear services" },
      { slug: "linear-patterns", title: "Linear resource patterns" },
      { slug: "injectable", title: "Injectable" },
      { slug: "lifecycle", title: "Lifecycle hooks" },
      { slug: "runtime-validation", title: "Runtime validation" },
      { slug: "registry-overrides", title: "Registry overrides" },
      { slug: "scope-guard", title: "Scope guard" },
      { slug: "container-guard", title: "Container guard" },
      { slug: "patterns", title: "Patterns and best practices" },
      { slug: "faq", title: "FAQ" },
    ],
  },
  {
    name: "Scopes and memory",
    docs: [
      { slug: "scopes-and-lifetimes", title: "Scopes and lifetimes" },
      { slug: "ownership-and-memory", title: "Ownership and memory" },
    ],
  },
  {
    name: "Correctness",
    docs: [
      { slug: "compile-time-validation", title: "Compile-time validation" },
      { slug: "diagnostics", title: "Diagnostics" },
      { slug: "reentrancy", title: "Re-entrancy guard" },
      { slug: "construction-ordering", title: "Construction ordering" },
      { slug: "concurrency", title: "Concurrency" },
    ],
  },
  {
    name: "Testing and examples",
    docs: [
      { slug: "testing", title: "Testing mjdi applications" },
      { slug: "examples-guide", title: "Examples guide" },
      { slug: "composition-roots", title: "Composition-root templates" },
    ],
  },
  {
    name: "Graph intelligence and tooling",
    docs: [
      { slug: "graph-export", title: "Graph export" },
      { slug: "graph-visualization", title: "Graph visualization" },
      { slug: "graph-diff", title: "Graph diff" },
      { slug: "explain-resolution", title: "Explain resolution" },
      { slug: "ide-integration", title: "IDE integration" },
    ],
  },
  {
    name: "Reference",
    docs: [
      { slug: "api-reference", title: "API reference" },
      { slug: "architecture", title: "Architecture" },
      { slug: "docs-website", title: "Documentation website" },
      { slug: "technical-investigation", title: "Technical investigation" },
      { slug: "acceptance-criteria", title: "Acceptance criteria" },
      { slug: "known-limitations", title: "Known limitations" },
      { slug: "mcp-server", title: "MCP server" },
      { slug: "changelog", title: "Changelog" },
    ],
  },
  {
    name: "Observability and performance",
    docs: [
      { slug: "lifecycle-tracing", title: "Lifecycle tracing" },
      { slug: "cache-statistics", title: "Cache statistics" },
      { slug: "performance", title: "Performance benchmarks" },
    ],
  },
];

const NAV_BY_VERSION: Record<string, DocSection[]> = {
  "0.10.0": DOCS_NAV,
  "0.9.0": DOCS_NAV_090,
  "0.8.0": DOCS_NAV_080,
  "0.7.0": DOCS_NAV_070,
  "0.6.0": DOCS_NAV_060,
  "0.5.0": DOCS_NAV_050,
  "0.4.0": DOCS_NAV_040,
};

/** Section/entry layout for one version (nav order drives sidebar and pager). */
export function navFor(version: string): DocSection[] {
  return NAV_BY_VERSION[version] ?? DOCS_NAV;
}

// ---------------------------------------------------------------------------
// Slug index (per version)
// ---------------------------------------------------------------------------

interface SlugIndex {
  slugToTitle: Map<string, string>;
  slugToSection: Map<string, DocSection>;
  slugs: string[];
}

const slugIndexCache = new Map<string, SlugIndex>();

function slugIndex(version: string): SlugIndex {
  const cached = slugIndexCache.get(version);
  if (cached) return cached;
  const index: SlugIndex = {
    slugToTitle: new Map(),
    slugToSection: new Map(),
    slugs: [],
  };
  for (const section of navFor(version)) {
    for (const entry of section.docs) {
      index.slugToTitle.set(entry.slug, entry.title);
      index.slugToSection.set(entry.slug, section);
      index.slugs.push(entry.slug);
    }
  }
  slugIndexCache.set(version, index);
  return index;
}

export function listDocSlugs(version: string = LATEST_DOC_VERSION): string[] {
  return [...slugIndex(version).slugs];
}

export function isValidSlug(
  slug: string,
  version: string = LATEST_DOC_VERSION
): boolean {
  return slugIndex(version).slugToSection.has(slug);
}

function sectionOfSlug(slug: string, version: string): string {
  return slugIndex(version).slugToSection.get(slug)?.name ?? "Reference";
}

// ---------------------------------------------------------------------------
// File access
// ---------------------------------------------------------------------------

function docsRootFor(version: string): string {
  if (version === LATEST_DOC_VERSION) return DOCS_ROOT;
  return path.join(process.cwd(), "content", "docs", version);
}

function docPath(version: string, slug: string): string {
  return path.join(docsRootFor(version), `${slug}.md`);
}

/** Source location to display in the UI ("mjdi/docs/x.md" vs a snapshot). */
export function docSourceLabel(version: string, slug: string): string {
  if (version === LATEST_DOC_VERSION) return `mjdi/docs/${slug}.md`;
  return `content/docs/${version}/${slug}.md (archived snapshot)`;
}

/** GitHub-style slug for heading anchors; shared by renderer and TOC. */
export function slugifyHeading(text: string): string {
  return text
    .toLowerCase()
    .trim()
    .replace(/[`*~]/g, "")
    .replace(/[^\p{L}\p{N}\s_-]/gu, "")
    .replace(/\s+/g, "-")
    .replace(/-+/g, "-");
}

function stripMarkdown(text: string): string {
  return (
    text
      .replace(/\[([^\]]+)\]\([^)]*\)/g, "$1")
      // Keep underscores: they are part of symbol names (list_docs, use_value)
      // and GitHub-compatible heading slugs.
      .replace(/[`*~]/g, "")
      .replace(/\s+/g, " ")
      .trim()
  );
}

function extractHeadings(content: string): DocHeading[] {
  const headings: DocHeading[] = [];
  let inFence = false;
  for (const line of content.split("\n")) {
    if (line.trimStart().startsWith("```")) {
      inFence = !inFence;
      continue;
    }
    if (inFence) continue;
    const match = /^(#{2,3})\s+(.+)$/.exec(line);
    if (!match) continue;
    const text = stripMarkdown(match[2]);
    headings.push({
      id: slugifyHeading(text),
      text,
      level: match[1].length === 2 ? 2 : 3,
    });
  }
  return headings;
}

function parseDoc(slug: string, raw: string, version: string): DocMeta {
  const lines = raw.split("\n");
  // Title: the first level-1 heading; fall back to the curated nav title.
  let title = slugIndex(version).slugToTitle.get(slug) ?? slug;
  for (const line of lines) {
    const match = /^#\s+(.+)$/.exec(line);
    if (match) {
      title = stripMarkdown(match[1]);
      break;
    }
  }
  // Description: first non-heading, non-empty paragraph, before any list.
  let description = "";
  let inFence = false;
  for (const line of lines.slice(1)) {
    if (line.trimStart().startsWith("```")) {
      inFence = !inFence;
      continue;
    }
    if (inFence) continue;
    const trimmed = line.trim();
    if (!trimmed) continue;
    if (trimmed.startsWith("#")) break;
    if (
      trimmed.startsWith("|") ||
      trimmed.startsWith("-") ||
      trimmed.startsWith("*") ||
      trimmed.startsWith(">")
    ) {
      break;
    }
    description = stripMarkdown(trimmed);
    break;
  }
  return { slug, title, description, headings: extractHeadings(raw) };
}

const metaCache = new Map<string, { mtimeMs: number; meta: DocMeta }>();

function getCachedMeta(slug: string, version: string): DocMeta {
  const file = docPath(version, slug);
  const stat = fs.statSync(file);
  const cacheKey = `${version}:${slug}`;
  const cached = metaCache.get(cacheKey);
  if (cached && cached.mtimeMs === stat.mtimeMs) {
    return cached.meta;
  }
  const meta = parseDoc(slug, fs.readFileSync(file, "utf-8"), version);
  metaCache.set(cacheKey, { mtimeMs: stat.mtimeMs, meta });
  return meta;
}

export function getDocMeta(
  slug: string,
  version: string = LATEST_DOC_VERSION
): DocMeta | null {
  if (!isValidSlug(slug, version)) return null;
  const file = docPath(version, slug);
  if (!fs.existsSync(file)) return null;
  return getCachedMeta(slug, version);
}

export function getAllDocMetas(version: string = LATEST_DOC_VERSION): DocMeta[] {
  return listDocSlugs(version)
    .map((slug) => getDocMeta(slug, version))
    .filter((meta): meta is DocMeta => meta !== null);
}

export function getDocSections(version: string = LATEST_DOC_VERSION): DocSection[] {
  return navFor(version)
    .map((section) => ({
      name: section.name,
      docs: section.docs
        .map((entry) => getDocMeta(entry.slug, version))
        .filter((meta): meta is DocMeta => meta !== null),
    }))
    .filter((section) => section.docs.length > 0);
}

export interface DocContent extends DocMeta {
  content: string;
}

export function getDoc(
  slug: string,
  version: string = LATEST_DOC_VERSION
): DocContent | null {
  if (!isValidSlug(slug, version)) return null;
  const file = docPath(version, slug);
  if (!fs.existsSync(file)) return null;
  const meta = getCachedMeta(slug, version);
  return { ...meta, content: fs.readFileSync(file, "utf-8") };
}

/** The raw markdown file content (what the copy-as-markdown endpoints serve). */
export function getRawDoc(
  slug: string,
  version: string = LATEST_DOC_VERSION
): string | null {
  const doc = getDoc(slug, version);
  return doc ? doc.content : null;
}

/** Every page of a version concatenated with source separators, for LLMs. */
export function getDocBundle(version: string = LATEST_DOC_VERSION): string | null {
  const info = versionInfoOf(version);
  const metas = getAllDocMetas(version);
  if (!info || metas.length === 0) return null;
  const parts: string[] = [
    `# mjdi documentation bundle — version ${info.version} (${info.title})`,
    "",
    `Concatenated set of all ${metas.length} documentation pages for mjdi`,
    `${info.version}, joined in reading order. Each page starts at the`,
    "`<!-- docs/<slug>.md -->` marker below.",
  ];
  for (const meta of metas) {
    const raw = getRawDoc(meta.slug, version);
    if (raw !== null) {
      parts.push(`<!-- docs/${meta.slug}.md -->\n\n${raw}`);
    }
  }
  return parts.join("\n\n---\n\n");
}

export interface DocNeighbors {
  prev: { slug: string; title: string } | null;
  next: { slug: string; title: string } | null;
}

export function getDocNeighbors(
  slug: string,
  version: string = LATEST_DOC_VERSION
): DocNeighbors {
  const index = slugIndex(version);
  const slugs = index.slugs;
  const position = slugs.indexOf(slug);
  if (position === -1) return { prev: null, next: null };
  const prevSlug = position > 0 ? slugs[position - 1] : null;
  const nextSlug = position < slugs.length - 1 ? slugs[position + 1] : null;
  return {
    prev: prevSlug
      ? { slug: prevSlug, title: index.slugToTitle.get(prevSlug) ?? prevSlug }
      : null,
    next: nextSlug
      ? { slug: nextSlug, title: index.slugToTitle.get(nextSlug) ?? nextSlug }
      : null,
  };
}

export interface SearchHit {
  slug: string;
  title: string;
  snippet: string;
  where: "title" | "heading" | "body";
}

/** Plain-text full-text search over one documentation version. */
export function searchDocs(
  query: string,
  version: string = LATEST_DOC_VERSION,
  limit = 12
): SearchHit[] {
  const needle = query.trim().toLowerCase();
  if (needle.length < 2) return [];
  const hits: SearchHit[] = [];
  for (const meta of getAllDocMetas(version)) {
    const raw = fs.readFileSync(docPath(version, meta.slug), "utf-8");
    if (meta.title.toLowerCase().includes(needle)) {
      hits.push({
        slug: meta.slug,
        title: meta.title,
        snippet: meta.description,
        where: "title",
      });
      continue;
    }
    const heading = meta.headings.find((h) => h.text.toLowerCase().includes(needle));
    if (heading) {
      hits.push({
        slug: meta.slug,
        title: meta.title,
        snippet: heading.text,
        where: "heading",
      });
      continue;
    }
    const line = raw
      .split("\n")
      .find(
        (l) =>
          !l.startsWith("#") &&
          !l.trimStart().startsWith("```") &&
          l.toLowerCase().includes(needle)
      );
    if (line) {
      hits.push({
        slug: meta.slug,
        title: meta.title,
        snippet: stripMarkdown(line).slice(0, 160),
        where: "body",
      });
    }
  }
  return hits.slice(0, limit);
}

// ---------------------------------------------------------------------------
// Examples (always the current repository state, not versioned)
// ---------------------------------------------------------------------------

export interface ExampleInfo {
  name: string;
  description: string;
}

export function listExamples(): ExampleInfo[] {
  if (!fs.existsSync(EXAMPLES_ROOT)) return [];
  return fs
    .readdirSync(EXAMPLES_ROOT, { withFileTypes: true })
    .filter((entry) => entry.isDirectory())
    .map((entry) => {
      const appFile = path.join(EXAMPLES_ROOT, entry.name, "app.mojo");
      let description = "";
      if (fs.existsSync(appFile)) {
        const firstComment = fs
          .readFileSync(appFile, "utf-8")
          .split("\n")
          .find((line) => line.startsWith("#") && !line.startsWith("#!"));
        if (firstComment) {
          description = stripMarkdown(firstComment.replace(/^#+\s*/, ""));
        }
      }
      return { name: entry.name, description };
    });
}

export function getExample(name: string): { name: string; content: string } | null {
  if (!/^[a-z0-9_]+$/.test(name)) return null;
  const appFile = path.join(EXAMPLES_ROOT, name, "app.mojo");
  if (!fs.existsSync(appFile)) return null;
  return { name, content: fs.readFileSync(appFile, "utf-8") };
}

// ---------------------------------------------------------------------------
// Link rewriting
// ---------------------------------------------------------------------------

/**
 * Rewrite the documentation's internal links for one version:
 *   [x](providers.md)          -> [x](/docs/<version>/providers)
 *   [x](providers.md#anchor)   -> [x](/docs/<version>/providers#anchor)
 *   [x](../CHANGELOG.md)       -> [x](/docs/<version>/changelog)
 * Anchors and external http(s) links pass through untouched.
 */
export function rewriteDocLinks(
  content: string,
  version: string = LATEST_DOC_VERSION
): string {
  return content.replace(
    /\]\(([^)\s]+?)(?:\.md)?(#[^)\s]*)?\)/g,
    (match, target: string, anchor: string | undefined) => {
      if (/^(https?:)?\/\//.test(target) || target.startsWith("#")) return match;
      if (target.startsWith("../")) {
        target = target.replace(/^\.\.\//, "").replace(/^CHANGELOG$/, "changelog");
      }
      if (!/^[a-z0-9_-]+$/.test(target)) return match;
      if (target === "index") {
        return `](/docs/${version}${anchor ?? ""})`;
      }
      return `](/docs/${version}/${target}${anchor ?? ""})`;
    }
  );
}
