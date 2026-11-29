# mjdi website

The documentation website and MCP endpoint for
[mjdi](../README.md) — the compile-time-first dependency injection library
for Mojo. The site renders the repository's `docs/*.md` at request time, so
the published documentation can never drift from the repository, and serves
**versioned URLs** (`/docs/0.7.0/...`) with archived-release snapshots —
every page copyable as markdown.

## Routes

| Route                           | What it serves                                                                                        |
| ------------------------------- | ----------------------------------------------------------------------------------------------------- |
| `/`                             | Landing page: features, verified quickstart, live MCP playground.                                     |
| `/docs`                         | Redirects to the latest documentation version.                                                        |
| `/docs/latest/...`              | Alias that redirects to the latest version's canonical URLs.                                          |
| `/docs/[version]`               | Documentation overview of one version (renders that version's `docs/index.md`).                       |
| `/docs/[version]/[slug]`        | One documentation page of one version: table of contents, prev/next, copy-as-markdown, search.        |
| `/api/docs`                     | Documentation metadata for one version (`?version=`, default latest): titles, descriptions, headings. |
| `/api/docs/[version]/[slug].md` | Raw markdown of one page (`text/markdown`, `?download=1` to save).                                    |
| `/api/docs/[version]/bundle.md` | Every page of one version concatenated in reading order.                                              |
| `/llms.txt`                     | LLM-discovery manifest: versioned page URLs, raw endpoints, MCP.                                      |
| `/api/mcp`                      | MCP endpoint — see [`docs/mcp-server.md`](../docs/mcp-server.md).                                     |

Legacy unversioned links (`/docs/<slug>`) redirect to the same page in the
latest version, so nothing that linked the previous site breaks.

## Documentation versions

- The **latest** version (0.7.0) is rendered live from `mjdi/docs/*.md` —
  single source of truth, no copied content.
- **Archived** versions are frozen snapshots of the release zips, extracted
  by `scripts/snapshot_archived_docs.py` into `content/docs/<version>/`.
  They never change.
- Version constants and the switcher data live in
  `src/lib/docs-versions.ts` (`DOC_VERSIONS`); each version's navigation map
  lives in `src/lib/docs-server.ts` (`NAV_BY_VERSION`). Adding a release:
  cut the zip, snapshot the outgoing version, add the new one to both maps.

## Copy as markdown

- Every page has a **Copy page** button (raw markdown, page URL, raw view,
  `.md` download) and per-code-block copy buttons.
- The raw source of every page is a stable URL:
  `/api/docs/<version>/<page>.md` (`text/markdown`).
- `/api/docs/<version>/bundle.md` returns the whole version concatenated.

## Stack

- **Next.js 16** (App Router) + **TypeScript**
- **Tailwind CSS 4** with shadcn/ui components (New York style) and Lucide icons
- **TanStack Query** for server state (docs metadata, raw-markdown fetches,
  MCP playground calls)
- **ESLint** (`eslint-config-next`) and **Prettier**
  (`prettier-plugin-tailwindcss`)
- **Husky** + **lint-staged**: staged `src/**` files are prettier-formatted
  and eslint-fixed on every commit
- `react-markdown` + `remark-gfm` + `rehype-highlight` for the docs pages

## Commands

```sh
bun install      # install dependencies (also installs husky hooks)
bun run dev      # dev server on http://localhost:3000
bun run lint     # ESLint
bun run format   # Prettier (write); bun run format:check to verify
bun run build    # production build (standalone output)
bun run start    # run the production build
```

## How the docs flow works

- `src/lib/docs-server.ts` reads markdown with node `fs`: the latest version
  from `../docs/*.md`, archived versions from `content/docs/<version>/`.
  There is no copied content for the latest version: editing
  `docs/getting-started.md` changes the website on the next request.
- The navigation maps (`DOCS_NAV` per version) define the sidebar sections,
  the overview order and the prev/next links. Keep them in sync with each
  version's `docs/index.md` when adding a page.
- `src/lib/docs-versions.ts` is the client-safe version module (no node
  imports) shared by client components and the server module.
- The markdown renderer (`src/components/markdown.tsx`) uses the same
  GitHub-style heading-slug algorithm as the server-side table of contents,
  so the docs' own cross-reference anchors (`page.md#section`) work
  unchanged; internal `.md` links are rewritten to versioned
  `/docs/<version>/<slug>` URLs.
- The MCP endpoint (`src/app/api/mcp/route.ts`) exposes the same files as
  nine version-aware tools and versioned resources
  (`mjdi://docs/<version>/<slug>`) over JSON-RPC 2.0 — no caching layer, no
  build step, no authentication (read-only mirror).

## Development notes

- The docs pages are server components; the sidebar, version switcher,
  copy button, search dialog, theme toggle and MCP playground are client
  components.
- Code fences in the docs use `mojo`, `sh`, `bash` or no language;
  `rehype-highlight` runs with `ignoreMissing` so unknown languages render
  as plain monospace instead of failing.
- The dev script writes `dev.log` in this directory.

## Deployment

The website has three supported deployment targets:

### Netlify (full server: SSR + `/api/mcp` + `/api/docs`)

`netlify.toml` in this directory is preconfigured. Point a Netlify site at
the repository — the build copies `mjdi/docs` and `mjdi/examples` into the
app (`repo-docs/` / `repo-examples/`), and `outputFileTracingIncludes` in
`next.config.ts` ships them inside the serverless bundle:

```sh
# local sanity check of the same build:
cd website
bun install && cp -r ../docs repo-docs && cp -r ../examples repo-examples && bun run build
```

### Bare metal / any Docker host (full server)

A multi-stage `Dockerfile` builds the standalone output with the docs and
examples baked in. Build from the **project root** (the directory
containing `website/`, `docs/` and `examples/`):

```sh
docker build -f website/Dockerfile -t mjdi-website .
docker run --rm -p 3000:3000 mjdi-website
# docs at /docs/0.7.0/..., MCP endpoint at /api/mcp
```

A `Caddyfile` example for TLS termination on a bare-metal box ships next to
the Dockerfile.

### GitHub Pages (static docs export, no server endpoints)

`bun run build:pages` (`website/scripts/build-pages.mjs`) produces a fully
static export in `out/`: every documentation page for every version, the
copy-as-markdown control (content is server-rendered into each page), and
the raw markdown of every page baked as `/api-data/<version>/<page>.md`
static files. The `/api/mcp` and `/api/docs` server routes are excluded
(and the MCP playground shows a notice on static deployments). The
`.github/workflows/website-pages.yml` workflow runs this automatically:
project sites get `NEXT_PUBLIC_BASE_PATH=/<repo>/` (override with the
`PAGES_BASE_PATH` repository variable); enable GitHub Pages from the
"GitHub Pages" environment after the first run.

```sh
# local static export:
cd website && bun install --frozen-lockfile && bun run build:pages
# serve out/ with any static file server
```

## Verified behavior

Before release, the following were exercised in a real browser: landing
page render and MCP playground round-trip, docs overview, every doc page
navigation across the served versions, the version switcher (page-preserving
switch), the copy-as-markdown button (clipboard write + toast), raw
markdown and bundle endpoints, search (`Ctrl-K`) navigation to page and
heading anchors, dark mode toggle, mobile layout, sticky footer, and the
full MCP protocol suite including versioned tools and resources (see
`docs/mcp-server.md` § 8).
