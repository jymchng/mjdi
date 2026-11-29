import Link from "next/link";

import { GraphViewer, type GraphExport } from "@/components/site/graph-viewer";

import { LATEST_DOC_VERSION, SITE_BASE_PATH } from "@/lib/docs-versions";

/** The interactive mjdi dependency graph viewer (P1-02). */
export default function GraphViewerPage() {
  // The showcase fixture is rendered server-side for the first paint;
  // the client component then owns interaction and further loading.
  let initial: GraphExport | null = null;
  try {
    // Server-side: read the fixture checked in by
    // scripts/export_graph_fixtures.sh — a REAL mjdi export.
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    const fs = require("fs") as typeof import("fs");
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    const path = require("path") as typeof import("path");
    const file = path.join(process.cwd(), "public", "graph-fixtures", "showcase.json");
    initial = JSON.parse(fs.readFileSync(file, "utf-8")) as GraphExport;
  } catch {
    initial = null;
  }

  return (
    <main className="container mx-auto max-w-5xl px-4 py-10">
      <h1 className="mb-2 text-3xl font-bold">mjdi dependency graph viewer</h1>
      <p className="text-muted-foreground mb-2">
        An interactive view of the compile-time dependency graph, consuming real{" "}
        <code className="bg-muted rounded px-1">mjdi.graph/1</code> exports — the output
        of <code className="bg-muted rounded px-1">graph_json[registry]()</code>. The
        fixtures are regenerated from the library by{" "}
        <code className="bg-muted rounded px-1">scripts/export_graph_fixtures.sh</code>;
        CI verifies they never drift.
      </p>
      <p className="mb-6 text-sm">
        <Link
          className="underline"
          href={`/docs/${LATEST_DOC_VERSION}/graph-visualization`}
        >
          Read the graph visualization guide
        </Link>{" "}
        ·{" "}
        <Link className="underline" href={`/docs/${LATEST_DOC_VERSION}/graph-export`}>
          Export your own graph
        </Link>
      </p>
      <GraphViewer initialGraph={initial} />
      <p className="text-muted-foreground mt-8 text-xs">
        Static host note: on the GitHub Pages export the fixture loading uses the baked
        base path ({SITE_BASE_PATH || "root"}); the paste loader works everywhere.
      </p>
    </main>
  );
}
