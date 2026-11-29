/**
 * Pure logic for the P2-14 MCP tools.
 *
 * Deliberately dependency-free (no zod, no filesystem, no Next imports):
 * every function takes its data as an argument, so the bun test suite
 * (website/tests/mcp-tools.test.ts) can exercise it without the website's
 * node_modules. The route layer (app/api/mcp/route.ts) supplies the data
 * from the repository tree and validates argument shapes.
 *
 * Security posture (docs/security-posture.md): read-only lookups and
 * searches, size-capped parsing, deterministic results, no execution and
 * no server-side state.
 */

// ---------------------------------------------------------------------------
// Diagnostics lookup
// ---------------------------------------------------------------------------

export interface CatalogEntry {
  id: string;
  title: string;
  severity: string;
  stage: string;
  cause?: string;
  fix?: string;
  quick_fix?: string;
  example_bad?: string;
  example_good?: string;
  message_pattern?: string;
  docs?: string;
  [key: string]: unknown;
}

export interface DiagnosticsLookupResult {
  query: string;
  catalog_release: string;
  matches: CatalogEntry[];
  retired: Record<string, string>;
}

/**
 * Look up diagnostics by stable ID (exact, case-insensitive) or by a
 * substring query over id/title/cause. Deterministic: ID matches first,
 * then title/cause substring matches in catalog order.
 */
export function lookupDiagnostics(
  catalog: {
    count?: number;
    diagnostics: CatalogEntry[];
    retired_ids?: Record<string, string>;
  },
  query: string,
  catalogRelease: string,
  limit = 10
): DiagnosticsLookupResult {
  const q = query.trim().toLowerCase();
  if (q.length < 2) {
    throw new Error(
      "diagnostic lookup needs at least 2 characters (a stable ID like MJDI-E001, or a search term)"
    );
  }
  const retired = catalog.retired_ids ?? {};
  const exact = catalog.diagnostics.filter((d) => d.id.toLowerCase() === q);
  const partial = exact.length
    ? []
    : catalog.diagnostics.filter(
        (d) =>
          d.id.toLowerCase().includes(q) ||
          d.title.toLowerCase().includes(q) ||
          (d.cause ?? "").toLowerCase().includes(q)
      );
  const matches = (exact.length ? exact : partial).slice(0, limit);
  const retiredHit = Object.keys(retired).filter((id) => id.toLowerCase().includes(q));
  return {
    query,
    catalog_release: catalogRelease,
    matches,
    retired: Object.fromEntries(retiredHit.map((id) => [id, retired[id]])),
  };
}

// ---------------------------------------------------------------------------
// API symbol lookup
// ---------------------------------------------------------------------------

export interface SymbolLookupResult {
  symbol: string;
  found: boolean;
  reference: string | null;
  mentioned_in: string[];
}

/**
 * Extract the API-reference section that documents `symbol` (a
 * `### <symbol>` heading in the generated api-reference.md), plus the
 * other pages that mention it. Deterministic; references point at the
 * versioned docs the caller resolved.
 */
export function lookupSymbol(
  apiReference: string,
  symbol: string,
  docsMentions: string[]
): SymbolLookupResult {
  const clean = symbol.trim();
  if (!/^[A-Za-z_]\w*$/.test(clean)) {
    throw new Error(`not a plausible mjdi symbol: '${symbol}'`);
  }
  const lines = apiReference.split("\n");
  // The generated reference writes headings as `### \`symbol\``; accept the
  // plain form too so hand-written reference sections keep working.
  const startIdx = lines.findIndex(
    (l) => l.trimEnd() === `### ${clean}` || l.trimEnd() === `### \`${clean}\``
  );
  if (startIdx === -1) {
    return {
      symbol: clean,
      found: false,
      reference: null,
      mentioned_in: docsMentions,
    };
  }
  const endIdx = lines.findIndex((l, i) => i > startIdx && /^#{2,3}\s/.test(l));
  const body = lines
    .slice(startIdx, endIdx === -1 ? lines.length : endIdx)
    .join("\n")
    .trimEnd();
  return {
    symbol: clean,
    found: true,
    reference: body,
    mentioned_in: docsMentions,
  };
}

/** Pages whose body mentions the symbol (outside fences is fine — prose counts). */
export function pagesMentioning(
  docs: { slug: string; content: string }[],
  symbol: string
): string[] {
  const re = new RegExp(`\\b${symbol}\\b`);
  return docs.filter((d) => re.test(d.content)).map((d) => d.slug);
}

// ---------------------------------------------------------------------------
// Example search
// ---------------------------------------------------------------------------

export interface ExampleHit {
  name: string;
  description: string;
  matched_lines: { line: number; text: string }[];
}

/**
 * Search example sources (and their descriptions) for a query.
 * Deterministic: line numbers in ascending order, examples in listing
 * order. The query is a plain case-insensitive substring — no regex
 * from the client, so no pattern-injection cost.
 */
export function searchExamples(
  examples: { name: string; description: string; content: string }[],
  query: string,
  limit = 8
): ExampleHit[] {
  const q = query.trim().toLowerCase();
  if (q.length < 2) {
    throw new Error("example search needs at least 2 characters");
  }
  const hits: ExampleHit[] = [];
  for (const example of examples) {
    const matched_lines: { line: number; text: string }[] = [];
    example.content.split("\n").forEach((line, i) => {
      if (line.toLowerCase().includes(q) && matched_lines.length < 5) {
        matched_lines.push({ line: i + 1, text: line.trim().slice(0, 160) });
      }
    });
    if (example.description.toLowerCase().includes(q) || matched_lines.length) {
      hits.push({
        name: example.name,
        description: example.description,
        matched_lines,
      });
      if (hits.length >= limit) break;
    }
  }
  return hits;
}

// ---------------------------------------------------------------------------
// Release notes lookup
// ---------------------------------------------------------------------------

export interface ReleaseNotesResult {
  version: string;
  released: string | null;
  title: string | null;
  status: string | null;
  notes: string | null;
  notes_url: string;
}

/**
 * Extract one release's notes section from a changelog document
 * (`## <version> ...` up to the next `## ` heading). Deterministic;
 * returns null notes when the changelog has no such section.
 */
export function extractReleaseNotes(changelog: string, version: string): string | null {
  const lines = changelog.split("\n");
  const start = lines.findIndex((l) => l.startsWith("## ") && l.includes(version));
  if (start === -1) return null;
  let end = lines.length;
  for (let i = start + 1; i < lines.length; i++) {
    if (lines[i].startsWith("## ")) {
      end = i;
      break;
    }
  }
  return lines.slice(start, end).join("\n").trimEnd();
}

// ---------------------------------------------------------------------------
// Graph artifact validation
// ---------------------------------------------------------------------------

export const GRAPH_MAX_BYTES = 256 * 1024;

export interface GraphProblem {
  path: string;
  message: string;
}

export interface GraphValidationResult {
  valid: boolean;
  format: "mjdi.graph/1" | "dot" | "unknown";
  node_count: number;
  edge_count: number;
  services: string[];
  cycles: string[][];
  problems: GraphProblem[];
}

function detectCycles(
  nodes: string[],
  edges: { consumer: string; dependency: string }[]
): string[][] {
  const adjacency = new Map<string, string[]>();
  for (const node of nodes) adjacency.set(node, []);
  for (const edge of edges) {
    if (!adjacency.has(edge.consumer)) continue;
    adjacency.get(edge.consumer)!.push(edge.dependency);
  }
  const cycles: string[][] = [];
  const state = new Map<string, 0 | 1 | 2>(); // 0 unvisited, 1 in-stack, 2 done
  const stack: string[] = [];
  const dfs = (node: string): void => {
    state.set(node, 1);
    stack.push(node);
    for (const next of adjacency.get(node) ?? []) {
      const s = state.get(next) ?? 0;
      if (s === 1) {
        const from = stack.indexOf(next);
        cycles.push([...stack.slice(from), next]);
      } else if (s === 0) {
        dfs(next);
      }
    }
    stack.pop();
    state.set(node, 2);
  };
  for (const node of nodes) {
    if ((state.get(node) ?? 0) === 0) dfs(node);
  }
  return cycles.slice(0, 10);
}

/**
 * Validate a graph artifact. JSON must match the `mjdi.graph/1` schema
 * (schema string, node objects with service/provider/lifetime, edge
 * objects with consumer/dependency); DOT is validated structurally
 * (digraph header, balanced braces, statements). Reports cycles in the
 * edge set. No content is executed or stored.
 */
export function validateGraph(input: string): GraphValidationResult {
  const bytes = Buffer.byteLength(input, "utf8");
  if (bytes > GRAPH_MAX_BYTES) {
    throw new Error(
      `graph artifact too large: ${bytes} bytes (limit ${GRAPH_MAX_BYTES})`
    );
  }
  const trimmed = input.trim();
  if (!trimmed) {
    throw new Error("graph artifact is empty");
  }

  if (trimmed.startsWith("{")) {
    let parsed: unknown;
    try {
      parsed = JSON.parse(trimmed);
    } catch (err) {
      throw new Error(
        `graph artifact is not valid JSON: ${(err as Error).message.split("\n")[0]}`
      );
    }
    const problems: GraphProblem[] = [];
    const obj = parsed as Record<string, unknown>;
    if (obj.schema !== "mjdi.graph/1") {
      problems.push({
        path: "schema",
        message: `expected "mjdi.graph/1", got ${JSON.stringify(obj.schema)}`,
      });
    }
    if (!Array.isArray(obj.nodes)) {
      problems.push({ path: "nodes", message: "must be an array" });
    }
    if (!Array.isArray(obj.edges)) {
      problems.push({ path: "edges", message: "must be an array" });
    }
    const nodesRaw = (Array.isArray(obj.nodes) ? obj.nodes : []) as Record<
      string,
      unknown
    >[];
    const edgesRaw = (Array.isArray(obj.edges) ? obj.edges : []) as Record<
      string,
      unknown
    >[];
    const services: string[] = [];
    nodesRaw.forEach((n, i) => {
      if (typeof n.service !== "string" || !n.service) {
        problems.push({
          path: `nodes[${i}].service`,
          message: "must be a non-empty string",
        });
      } else {
        services.push(n.service);
      }
      if (typeof n.provider !== "string") {
        problems.push({ path: `nodes[${i}].provider`, message: "must be a string" });
      }
      if (typeof n.lifetime !== "string") {
        problems.push({ path: `nodes[${i}].lifetime`, message: "must be a string" });
      }
    });
    const edges = edgesRaw.map((e, i) => {
      if (typeof e.consumer !== "string" || !e.consumer) {
        problems.push({
          path: `edges[${i}].consumer`,
          message: "must be a non-empty string",
        });
      }
      if (typeof e.dependency !== "string" || !e.dependency) {
        problems.push({
          path: `edges[${i}].dependency`,
          message: "must be a non-empty string",
        });
      }
      return {
        consumer: String(e.consumer ?? ""),
        dependency: String(e.dependency ?? ""),
      };
    });
    const known = new Set(services);
    edges.forEach((e, i) => {
      if (e.consumer && !known.has(e.consumer)) {
        problems.push({
          path: `edges[${i}].consumer`,
          message: `unknown service '${e.consumer}'`,
        });
      }
      if (e.dependency && !known.has(e.dependency)) {
        problems.push({
          path: `edges[${i}].dependency`,
          message: `unknown service '${e.dependency}'`,
        });
      }
    });
    const cycles = detectCycles(services, edges);
    return {
      valid: problems.length === 0,
      format: "mjdi.graph/1",
      node_count: nodesRaw.length,
      edge_count: edgesRaw.length,
      services,
      cycles,
      problems,
    };
  }

  if (/^digraph\b|^graph\b/.test(trimmed)) {
    const problems: GraphProblem[] = [];
    const opens = (trimmed.match(/\{/g) ?? []).length;
    const closes = (trimmed.match(/\}/g) ?? []).length;
    if (opens !== closes) {
      problems.push({
        path: "body",
        message: `unbalanced braces: ${opens} open, ${closes} close`,
      });
    }
    if (!/\bnode\b|\bedge\b|->/.test(trimmed)) {
      problems.push({ path: "body", message: "no node or edge statements found" });
    }
    const nodeCount = (trimmed.match(/->/g) ?? []).length;
    return {
      valid: problems.length === 0,
      format: "dot",
      node_count: nodeCount,
      edge_count: nodeCount,
      services: [],
      cycles: [],
      problems,
    };
  }

  return {
    valid: false,
    format: "unknown",
    node_count: 0,
    edge_count: 0,
    services: [],
    cycles: [],
    problems: [
      {
        path: "",
        message:
          "unrecognized format: expected a mjdi.graph/1 JSON object or Graphviz DOT",
      },
    ],
  };
}
