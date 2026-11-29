import type { NextConfig } from "next";

/**
 * Build modes:
 *
 * - default (`next build`): standalone Node output — the mode used by the
 *   Dockerfile (bare metal) and Netlify, with the /api/mcp and /api/docs
 *   server routes intact.
 * - `PAGES_EXPORT=1` (`next build` via `scripts/build-pages.mjs`): a fully
 *   static export for GitHub Pages. The server routes are removed from the
 *   build by the script; raw markdown is baked into /api-data static files;
 *   set NEXT_PUBLIC_BASE_PATH to the site's sub-path (e.g. /<repo>).
 */
const isPagesExport = process.env.PAGES_EXPORT === "1";

const nextConfig: NextConfig = {
  output: isPagesExport ? "export" : "standalone",
  basePath: process.env.NEXT_PUBLIC_BASE_PATH || undefined,
  images: { unoptimized: true },
  /*
   * docs-server reads mjdi's documentation and example sources from disk at
   * request time (single source of truth). Bundled deployments copy them
   * into the app directory as `repo-docs` / `repo-examples`; this tells the
   * file tracer (and the Netlify Next runtime) to ship them with the bundle.
   */
  outputFileTracingIncludes: {
    "/**": [
      "./repo-docs/**",
      "./repo-examples/**",
      "./repo-diagnostics/**",
      "./content/**",
    ],
  },
  /* config options here */
  typescript: {
    ignoreBuildErrors: true,
  },
  reactStrictMode: false,
};

export default nextConfig;
