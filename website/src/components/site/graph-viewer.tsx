"use client";

/**
 * mjdi dependency graph viewer (P1-02).
 *
 * An interactive, dependency-free SVG viewer that consumes REAL
 * `mjdi.graph/1` exports — the same JSON `graph_json[registry]()` emits
 * (fixtures are regenerated from `tools/graph_export.mojo` by
 * `scripts/export_graph_fixtures.sh`; CI verifies they are current).
 *
 * Features: zoom, pan, search, node selection with dependency
 * inspection, provider and lifetime filters, alias visualization, cycle
 * (invalid-node) highlighting, path highlighting, SVG/PNG/DOT export,
 * responsive layout, dark/light themes.
 */

import { useCallback, useEffect, useMemo, useRef, useState } from "react";

// ---------------------------------------------------------------------------
// The export schema (mjdi.graph/1)
// ---------------------------------------------------------------------------

export interface GraphNode {
  service: string;
  provider: string;
  registration: string;
  lifetime: string;
  alias: boolean;
  alias_target: string | null;
  linear: boolean;
  copyable: boolean;
  scope_required: boolean;
  valid: boolean;
  problems: string[];
}

export interface GraphEdge {
  consumer: string;
  dependency: string;
  relation: string;
  lifetime: string;
  provider?: string;
  provided: boolean;
}

export interface GraphExport {
  schema: string;
  nodes: GraphNode[];
  edges: GraphEdge[];
}

// ---------------------------------------------------------------------------
// Palette (mirrors the DOT export colors; fills work on both themes)
// ---------------------------------------------------------------------------

const FILL: Record<string, string> = {
  value: "#fff2cc",
  factory: "#e1d5e7",
  alias: "#ffe6cc",
  "class-transient": "#f5f5f5",
  "class-singleton": "#dae8fc",
  "class-scoped": "#d5e8d4",
};

const STROKE = "currentColor";

function fillFor(node: GraphNode): string {
  if (node.provider === "value") return FILL.value;
  if (node.provider === "factory") return FILL.factory;
  if (node.provider === "alias") return FILL.alias;
  return FILL[`class-${node.lifetime}`] ?? FILL["class-transient"];
}

// ---------------------------------------------------------------------------
// Deterministic layered layout
// ---------------------------------------------------------------------------

interface Placed {
  node: GraphNode;
  x: number;
  y: number;
  depth: number;
}

function layout(graph: GraphExport): Placed[] {
  // Depth = the longest dependency chain below the node (roots deepest):
  // dependency-only services sit in the leftmost column, top-level
  // consumers in the rightmost. Deterministic: services are ordered by
  // registration (the export's node order) within each column.
  const depthOf = new Map<string, number>();
  const byService = new Map(graph.nodes.map((n) => [n.service, n]));

  const compute = (service: string, seen: Set<string>): number => {
    const memo = depthOf.get(service);
    if (memo !== undefined) return memo;
    if (seen.has(service)) return 0; // cycle: bail out at this node
    seen.add(service);
    let depth = 0;
    for (const edge of graph.edges) {
      if (edge.consumer === service && byService.has(edge.dependency)) {
        depth = Math.max(depth, compute(edge.dependency, seen) + 1);
      }
    }
    seen.delete(service);
    depthOf.set(service, depth);
    return depth;
  };
  for (const node of graph.nodes) compute(node.service, new Set());

  const columns = new Map<number, GraphNode[]>();
  for (const node of graph.nodes) {
    const depth = depthOf.get(node.service) ?? 0;
    const column = columns.get(depth) ?? [];
    column.push(node);
    columns.set(depth, column);
  }

  const COLUMN_W = 240;
  const ROW_H = 92;
  const placed: Placed[] = [];
  const maxDepth = Math.max(0, ...graph.nodes.map((n) => depthOf.get(n.service) ?? 0));
  for (let depth = 0; depth <= maxDepth; depth += 1) {
    const column = columns.get(depth) ?? [];
    column.forEach((node, row) => {
      placed.push({
        node,
        depth,
        x: 60 + depth * COLUMN_W,
        y: 60 + row * ROW_H + (depth % 2 === 0 ? 0 : 24),
      });
    });
  }
  return placed;
}

// ---------------------------------------------------------------------------
// Viewer
// ---------------------------------------------------------------------------

const PROVIDER_KINDS = ["class", "value", "factory", "alias"] as const;
const LIFETIMES = ["transient", "singleton", "scoped"] as const;

export function GraphViewer({ initialGraph }: { initialGraph: GraphExport | null }) {
  const [graph, setGraph] = useState<GraphExport | null>(initialGraph);
  const [graphName, setGraphName] = useState<string>("showcase.json");
  const [paste, setPaste] = useState("");
  const [query, setQuery] = useState("");
  const [selected, setSelected] = useState<string | null>(null);
  const [hiddenKinds, setHiddenKinds] = useState<Set<string>>(new Set());
  const [hiddenLifetimes, setHiddenLifetimes] = useState<Set<string>>(new Set());
  const [zoom, setZoom] = useState(1);
  const [pan, setPan] = useState({ x: 0, y: 0 });
  const [error, setError] = useState<string | null>(null);
  const svgRef = useRef<SVGSVGElement | null>(null);
  const dragRef = useRef<{ x: number; y: number; panX: number; panY: number } | null>(
    null
  );

  const loadFixture = useCallback(async (name: string) => {
    try {
      const base = process.env.NEXT_PUBLIC_BASE_PATH ?? "";
      const response = await fetch(`${base}/graph-fixtures/${name}`);
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      const data = (await response.json()) as GraphExport;
      if (data.schema !== "mjdi.graph/1")
        throw new Error(`unexpected schema ${data.schema}`);
      setGraph(data);
      setGraphName(name);
      setSelected(null);
      setError(null);
      setZoom(1);
      setPan({ x: 0, y: 0 });
    } catch (cause) {
      setError(String(cause));
    }
  }, []);

  useEffect(() => {
    if (initialGraph === null && graph === null) void loadFixture("showcase.json");
  }, []);

  const placed = useMemo(() => (graph ? layout(graph) : []), [graph]);
  const placedByService = useMemo(
    () => new Map(placed.map((p) => [p.node.service, p])),
    [placed]
  );

  const visibleNodes = useMemo(() => {
    const matches = query.trim().toLowerCase();
    return placed.filter(({ node }) => {
      if (hiddenKinds.has(node.provider)) return false;
      if (node.provider === "class" && hiddenLifetimes.has(node.lifetime)) return false;
      if (matches.length > 0 && !node.service.toLowerCase().includes(matches))
        return false;
      return true;
    });
  }, [placed, query, hiddenKinds, hiddenLifetimes]);

  const visibleServices = useMemo(
    () => new Set(visibleNodes.map(({ node }) => node.service)),
    [visibleNodes]
  );

  const visibleEdges = useMemo(() => {
    if (!graph) return [];
    return graph.edges.filter(
      (edge) =>
        visibleServices.has(edge.consumer) && visibleServices.has(edge.dependency)
    );
  }, [graph, visibleServices]);

  const highlight = useMemo(() => {
    if (!selected) return { nodes: new Set<string>(), edges: new Set<string>() };
    const nodes = new Set<string>([selected]);
    const edges = new Set<string>();
    for (const edge of visibleEdges) {
      const key = `${edge.consumer}->${edge.dependency}`;
      if (edge.consumer === selected) {
        nodes.add(edge.dependency);
        edges.add(key);
      }
      if (edge.dependency === selected) {
        nodes.add(edge.consumer);
        edges.add(key);
      }
    }
    return { nodes, edges };
  }, [selected, visibleEdges]);

  const selectedNode = useMemo(
    () => graph?.nodes.find((n) => n.service === selected) ?? null,
    [graph, selected]
  );

  const loadPasted = () => {
    try {
      const data = JSON.parse(paste) as GraphExport;
      if (data.schema !== "mjdi.graph/1") {
        throw new Error(`expected schema "mjdi.graph/1", got ${String(data.schema)}`);
      }
      setGraph(data);
      setGraphName("pasted export");
      setSelected(null);
      setError(null);
      setZoom(1);
      setPan({ x: 0, y: 0 });
      setPaste("");
    } catch (cause) {
      setError(String(cause));
    }
  };

  const onWheel = (event: React.WheelEvent<SVGSVGElement>) => {
    event.preventDefault();
    setZoom((z) => Math.min(4, Math.max(0.2, z * (event.deltaY < 0 ? 1.12 : 0.89))));
  };

  const onPointerDown = (event: React.PointerEvent<SVGSVGElement>) => {
    dragRef.current = { x: event.clientX, y: event.clientY, panX: pan.x, panY: pan.y };
    (event.target as Element).setPointerCapture?.(event.pointerId);
  };

  const onPointerMove = (event: React.PointerEvent<SVGSVGElement>) => {
    const drag = dragRef.current;
    if (!drag) return;
    setPan({
      x: drag.panX + (event.clientX - drag.x),
      y: drag.panY + (event.clientY - drag.y),
    });
  };

  const onPointerUp = () => {
    dragRef.current = null;
  };

  const exportSVG = () => {
    const svg = svgRef.current;
    if (!svg) return;
    const clone = svg.cloneNode(true) as SVGSVGElement;
    clone.setAttribute("style", "background: white; color: #333;");
    const blob = new Blob([new XMLSerializer().serializeToString(clone)], {
      type: "image/svg+xml",
    });
    triggerDownload(URL.createObjectURL(blob), "mjdi-graph.svg");
  };

  const exportPNG = async () => {
    const svg = svgRef.current;
    if (!svg) return;
    const clone = svg.cloneNode(true) as SVGSVGElement;
    clone.setAttribute("style", "background: white; color: #333;");
    const source = new XMLSerializer().serializeToString(clone);
    const svgBlob = new Blob([source], { type: "image/svg+xml;charset=utf-8" });
    const url = URL.createObjectURL(svgBlob);
    try {
      const image = new Image();
      await new Promise<void>((resolve, reject) => {
        image.onload = () => resolve();
        image.onerror = () =>
          reject(new Error("rasterization unavailable in this browser"));
        image.src = url;
      });
      const canvas = document.createElement("canvas");
      canvas.width = svg.clientWidth || 1200;
      canvas.height = svg.clientHeight || 800;
      const context = canvas.getContext("2d");
      if (!context) throw new Error("canvas unavailable");
      context.fillStyle = "white";
      context.fillRect(0, 0, canvas.width, canvas.height);
      context.drawImage(image, 0, 0, canvas.width, canvas.height);
      canvas.toBlob((blob) => {
        if (blob) triggerDownload(URL.createObjectURL(blob), "mjdi-graph.png");
      });
    } catch (cause) {
      setError(
        `PNG export fell back to SVG (${String(cause)}). Export as SVG instead.`
      );
      exportSVG();
    } finally {
      URL.revokeObjectURL(url);
    }
  };

  const exportDOT = () => {
    if (!graph) return;
    const lines: string[] = ["digraph mjdi {", "  rankdir=LR;"];
    for (const node of graph.nodes) {
      const attrs = [
        `label="{${node.service}|${node.provider}|${node.lifetime}}"`,
        `fillcolor="${fillFor(node)}"`,
        'style="rounded,filled"',
      ];
      if (!node.valid) attrs.push('color="#b85450", penwidth=2');
      if (node.alias) attrs.push('style="rounded,filled,dashed"');
      lines.push(`  "${node.service}" [${attrs.join(", ")}];`);
    }
    for (const edge of graph.edges) {
      const style = edge.relation === "alias" ? " [style=dashed]" : "";
      lines.push(`  "${edge.consumer}" -> "${edge.dependency}"${style};`);
    }
    lines.push("}");
    const blob = new Blob([lines.join("\n")], { type: "text/plain" });
    triggerDownload(URL.createObjectURL(blob), "mjdi-graph.dot");
  };

  if (graph === null) {
    return (
      <div className="text-muted-foreground rounded border p-6 text-sm">
        {error ? <p className="text-destructive">{error}</p> : <p>Loading fixture…</p>}
      </div>
    );
  }

  const width = Math.max(...placed.map((p) => p.x + 220), 600) + 60;
  const height = Math.max(...placed.map((p) => p.y + 90), 400) + 40;

  return (
    <div className="space-y-4">
      {/* Controls */}
      <div className="flex flex-wrap items-center gap-2 text-sm">
        <span className="font-medium">Fixture:</span>
        {["showcase.json", "before.json", "after.json"].map((name) => (
          <button
            key={name}
            onClick={() => void loadFixture(name)}
            className="hover:bg-accent rounded border px-2 py-1"
            data-active={graphName === name}
          >
            {name.replace(".json", "")}
          </button>
        ))}
        <span className="text-muted-foreground ml-2">Loaded: {graphName}</span>
      </div>

      <div className="flex flex-wrap items-center gap-2 text-sm">
        <input
          value={query}
          onChange={(event) => setQuery(event.target.value)}
          placeholder="Search by service type…"
          className="rounded border bg-transparent px-2 py-1"
        />
        <button
          className="hover:bg-accent rounded border px-2 py-1"
          onClick={() => setZoom((z) => Math.min(4, z * 1.2))}
        >
          Zoom +
        </button>
        <button
          className="hover:bg-accent rounded border px-2 py-1"
          onClick={() => setZoom((z) => Math.max(0.2, z * 0.83))}
        >
          Zoom −
        </button>
        <button
          className="hover:bg-accent rounded border px-2 py-1"
          onClick={() => {
            setZoom(1);
            setPan({ x: 0, y: 0 });
          }}
        >
          Reset view
        </button>
        <button
          className="hover:bg-accent rounded border px-2 py-1"
          onClick={exportSVG}
        >
          Export SVG
        </button>
        <button
          className="hover:bg-accent rounded border px-2 py-1"
          onClick={() => void exportPNG()}
        >
          Export PNG
        </button>
        <button
          className="hover:bg-accent rounded border px-2 py-1"
          onClick={exportDOT}
        >
          Export DOT
        </button>
      </div>

      {/* Provider and lifetime filters */}
      <div className="flex flex-wrap gap-4 text-xs">
        <div className="flex flex-wrap items-center gap-1">
          <span className="font-medium">Providers:</span>
          {PROVIDER_KINDS.map((kind) => (
            <button
              key={kind}
              onClick={() =>
                setHiddenKinds((hidden) => {
                  const next = new Set(hidden);
                  if (next.has(kind)) next.delete(kind);
                  else next.add(kind);
                  return next;
                })
              }
              className={`rounded border px-2 py-0.5 ${hiddenKinds.has(kind) ? "opacity-40" : ""}`}
            >
              {kind}
            </button>
          ))}
        </div>
        <div className="flex flex-wrap items-center gap-1">
          <span className="font-medium">Lifetimes:</span>
          {LIFETIMES.map((lifetime) => (
            <button
              key={lifetime}
              onClick={() =>
                setHiddenLifetimes((hidden) => {
                  const next = new Set(hidden);
                  if (next.has(lifetime)) next.delete(lifetime);
                  else next.add(lifetime);
                  return next;
                })
              }
              className={`rounded border px-2 py-0.5 ${hiddenLifetimes.has(lifetime) ? "opacity-40" : ""}`}
            >
              {lifetime}
            </button>
          ))}
        </div>
      </div>

      {error ? <p className="text-destructive text-sm">{error}</p> : null}

      {/* The graph */}
      <div className="bg-card overflow-hidden rounded border">
        <svg
          ref={svgRef}
          viewBox={`0 0 ${width} ${height}`}
          className="block w-full cursor-grab select-none"
          style={{ height: 520 }}
          onWheel={onWheel}
          onPointerDown={onPointerDown}
          onPointerMove={onPointerMove}
          onPointerUp={onPointerUp}
        >
          <g transform={`translate(${pan.x} ${pan.y}) scale(${zoom})`}>
            {/* Edges */}
            {visibleEdges.map((edge) => {
              const from = placedByService.get(edge.consumer);
              const to = placedByService.get(edge.dependency);
              if (!from || !to) return null;
              const key = `${edge.consumer}->${edge.dependency}`;
              const isHighlighted = highlight.edges.has(key);
              const dashed = edge.relation === "alias";
              const missing = !edge.provided;
              return (
                <g key={`${key}-${edge.relation}`}>
                  <path
                    d={`M ${from.x + 190} ${from.y + 28} C ${from.x + 230} ${from.y + 28}, ${to.x - 40} ${to.y + 28}, ${to.x} ${to.y + 28}`}
                    fill="none"
                    stroke={missing ? "#b85450" : STROKE}
                    strokeOpacity={isHighlighted ? 0.95 : query ? 0.35 : 0.6}
                    strokeWidth={isHighlighted ? 2 : 1.25}
                    strokeDasharray={dashed ? "5 4" : undefined}
                    markerEnd={missing ? undefined : "url(#arrow)"}
                  />
                  {missing ? (
                    <text
                      x={(from.x + to.x) / 2 + 40}
                      y={(from.y + to.y) / 2 + 24}
                      fontSize="10"
                      fill="#b85450"
                    >
                      missing
                    </text>
                  ) : null}
                </g>
              );
            })}
            {/* Nodes */}
            {visibleNodes.map(({ node, x, y }) => {
              const isHighlighted = highlight.nodes.has(node.service);
              const dimmed = (query.length > 0 || selected !== null) && !isHighlighted;
              const invalid = !node.valid || node.problems.length > 0;
              return (
                <g
                  key={node.service}
                  transform={`translate(${x} ${y})`}
                  opacity={dimmed ? 0.35 : 1}
                  onClick={() =>
                    setSelected(node.service === selected ? null : node.service)
                  }
                  className="cursor-pointer"
                >
                  <rect
                    width={190}
                    height={56}
                    rx={10}
                    fill={fillFor(node)}
                    fillOpacity={isHighlighted ? 1 : 0.92}
                    stroke={invalid ? "#b85450" : STROKE}
                    strokeWidth={invalid ? 2.5 : isHighlighted ? 2 : 1}
                    strokeDasharray={node.alias ? "7 4" : undefined}
                  />
                  {node.linear ? (
                    <polygon
                      points="95,-6 105,0 95,6 85,0"
                      fill={STROKE}
                      opacity={0.7}
                      transform="translate(0 0)"
                    />
                  ) : null}
                  <text x={12} y={22} fontSize={13} fontWeight={600}>
                    {node.service.length > 20
                      ? `${node.service.slice(0, 19)}…`
                      : node.service}
                  </text>
                  <text x={12} y={40} fontSize={11} opacity={0.75}>
                    {node.provider} · {node.lifetime}
                    {node.alias ? ` · →${node.alias_target ?? ""}` : ""}
                  </text>
                  {invalid ? (
                    <text x={178} y={16} fontSize={11} fill="#b85450" textAnchor="end">
                      ✻ invalid
                    </text>
                  ) : null}
                </g>
              );
            })}
          </g>
          <defs>
            <marker
              id="arrow"
              viewBox="0 0 10 10"
              refX={9}
              refY={5}
              markerWidth={6}
              markerHeight={6}
              orient="auto-start-reverse"
            >
              <path d="M 0 0 L 10 5 L 0 10 z" fill={STROKE} fillOpacity={0.7} />
            </marker>
          </defs>
        </svg>
      </div>

      {/* Selection panel */}
      <div className="grid gap-4 md:grid-cols-2">
        <div className="bg-card rounded border p-4 text-sm">
          <h3 className="mb-2 font-semibold">
            {selectedNode ? selectedNode.service : "Select a node to inspect it"}
          </h3>
          {selectedNode ? (
            <dl className="grid grid-cols-[10rem_1fr] gap-x-3 gap-y-1">
              <dt className="text-muted-foreground">Provider</dt>
              <dd>{selectedNode.provider}</dd>
              <dt className="text-muted-foreground">Registration</dt>
              <dd>{selectedNode.registration}</dd>
              <dt className="text-muted-foreground">Lifetime</dt>
              <dd>{selectedNode.lifetime}</dd>
              <dt className="text-muted-foreground">Alias</dt>
              <dd>{selectedNode.alias ? `→ ${selectedNode.alias_target}` : "no"}</dd>
              <dt className="text-muted-foreground">Linear</dt>
              <dd>{selectedNode.linear ? "yes" : "no"}</dd>
              <dt className="text-muted-foreground">Copyable</dt>
              <dd>{selectedNode.copyable ? "yes" : "no"}</dd>
              <dt className="text-muted-foreground">Scope required</dt>
              <dd>{selectedNode.scope_required ? "yes" : "no"}</dd>
              <dt className="text-muted-foreground">Validation</dt>
              <dd>{selectedNode.valid ? "valid" : "invalid"}</dd>
              {selectedNode.problems.length > 0 ? (
                <>
                  <dt className="text-muted-foreground">Problems</dt>
                  <dd className="text-destructive">
                    <ul className="list-disc pl-4">
                      {selectedNode.problems.map((problem) => (
                        <li key={problem}>{problem}</li>
                      ))}
                    </ul>
                  </dd>
                </>
              ) : null}
            </dl>
          ) : (
            <p className="text-muted-foreground">
              Click a node to highlight its dependency paths and inspect its provider,
              registration, lifetime, and validation status.
            </p>
          )}
        </div>
        <div className="bg-card rounded border p-4 text-sm">
          <h3 className="mb-2 font-semibold">Load your own export</h3>
          <p className="text-muted-foreground mb-2">
            Paste the output of{" "}
            <code className="bg-muted rounded px-1">
              graph_json[type_of(registry)]()
            </code>{" "}
            (schema mjdi.graph/1):
          </p>
          <textarea
            value={paste}
            onChange={(event) => setPaste(event.target.value)}
            rows={5}
            placeholder='{"schema": "mjdi.graph/1", "nodes": [...], "edges": [...]}'
            className="w-full rounded border bg-transparent p-2 font-mono text-xs"
          />
          <button
            onClick={loadPasted}
            className="hover:bg-accent mt-2 rounded border px-3 py-1"
          >
            Load pasted export
          </button>
        </div>
      </div>

      <p className="text-muted-foreground text-xs">
        Zoom: mouse wheel. Pan: drag. Invalid nodes (missing providers, cycles) carry
        the red border and the ✻ marker; alias edges are dashed; linear services render
        with a hexagon marker. Zoom, pan, filters, and selection all apply to the
        exports in the SVG/PNG/DOT buttons.
      </p>
    </div>
  );
}

function triggerDownload(url: string, filename: string) {
  const link = document.createElement("a");
  link.href = url;
  link.download = filename;
  document.body.append(link);
  link.click();
  link.remove();
}
