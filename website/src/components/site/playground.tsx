"use client";

import { useMemo, useState } from "react";

/**
 * The mjdi playground (P2-13).
 *
 * Serves **precomputed, verified** examples: every graph, output and
 * compiler rejection below was produced by the real toolchain at release
 * time (scripts/export_playground_artifacts.py) and frozen into
 * public/graph-fixtures/playground/artifacts.json. Nothing on this page
 * compiles or executes code on the server — the provenance banner states
 * exactly what was run and where.
 */

export interface PlaygroundValidation {
  fixture: string;
  code: string;
  expected_fragment: string;
  compiler_rejection: string;
}

export interface PlaygroundPreset {
  example: string;
  source: string;
  description: string;
  graph: {
    nodes: {
      service: string;
      provider: string;
      registration: string;
      lifetime: string;
    }[];
    edges: {
      consumer: string;
      dependency: string;
      relation: string;
      lifetime: string;
    }[];
  };
  dot: string;
  output: string;
  validation: PlaygroundValidation;
}

export interface PlaygroundProvenance {
  mjdi_version: string;
  mojo_version: string;
  generated_at: string;
  note: string;
}

type Tab = "source" | "registry" | "graph" | "output" | "validation";

const TABS: { id: Tab; label: string }[] = [
  { id: "source", label: "Dependency declarations" },
  { id: "registry", label: "Registry composition" },
  { id: "graph", label: "Dependency graph" },
  { id: "output", label: "Verified output" },
  { id: "validation", label: "Validation (compile-time)" },
];

function CopyButton({ text, label }: { text: string; label: string }) {
  const [copied, setCopied] = useState(false);
  return (
    <button
      type="button"
      className="bg-muted hover:bg-accent rounded px-2 py-1 text-xs"
      onClick={() => {
        void navigator.clipboard.writeText(text).then(() => {
          setCopied(true);
          setTimeout(() => setCopied(false), 1500);
        });
      }}
      aria-label={`Copy ${label}`}
    >
      {copied ? "Copied!" : `Copy ${label}`}
    </button>
  );
}

function shortName(service: string): string {
  // Graph exports carry module-qualified type names (e.g.
  // "examples.basic_wiring.UserService"); the short name is the readable
  // form, the raw value stays in the JSON view.
  return service.split(".").pop() ?? service;
}

export function Playground({
  presets,
  provenance,
  presetNames,
}: {
  presets: Record<string, PlaygroundPreset>;
  provenance: PlaygroundProvenance;
  presetNames: string[];
}) {
  const [preset, setPreset] = useState(presetNames[0]);
  const [tab, setTab] = useState<Tab>("source");
  const current = presets[preset];

  const nodeRows = useMemo(() => current.graph.nodes, [current]);
  const edgeRows = useMemo(() => current.graph.edges, [current]);

  return (
    <div className="min-w-0 space-y-6">
      {/* Provenance banner — states exactly what was run, and what is not. */}
      <div className="bg-muted border-border rounded-md border p-4 text-sm">
        <p className="font-semibold">Output provenance</p>
        <p className="text-muted-foreground mt-1">
          Every graph, output and compiler rejection on this page was produced by the
          real toolchain — <strong>mjdi {provenance.mjdi_version}</strong> on{" "}
          <strong>{provenance.mojo_version}</strong> — at release time (
          {provenance.generated_at}) and frozen into this page by{" "}
          <code className="bg-muted rounded px-1">
            scripts/export_playground_artifacts.py
          </code>
          . This playground{" "}
          <strong>does not compile or execute code on the server</strong>; the examples
          are runnable locally from{" "}
          <code className="bg-muted rounded px-1">{current.example}</code>.
        </p>
      </div>

      {/* Preset selector */}
      <div className="flex flex-wrap gap-2">
        {presetNames.map((name) => (
          <button
            key={name}
            type="button"
            onClick={() => setPreset(name)}
            className={`rounded px-3 py-1.5 text-sm ${
              name === preset
                ? "bg-primary text-primary-foreground"
                : "bg-muted hover:bg-accent"
            }`}
          >
            {name}
          </button>
        ))}
      </div>

      <p className="text-muted-foreground text-sm">
        {current.description} — runnable locally with{" "}
        <code className="bg-muted rounded px-1">mojo run -I . {current.example}</code>.
      </p>

      {/* Tab selector */}
      <div className="border-border flex flex-wrap gap-1 border-b">
        {TABS.map((t) => (
          <button
            key={t.id}
            type="button"
            onClick={() => setTab(t.id)}
            className={`px-3 py-2 text-sm ${
              tab === t.id
                ? "border-primary border-b-2 font-semibold"
                : "text-muted-foreground"
            }`}
          >
            {t.label}
          </button>
        ))}
      </div>

      {/* Tab panels */}
      {tab === "source" && (
        <div className="space-y-2">
          <div className="flex justify-end">
            <CopyButton text={current.source} label="source" />
          </div>
          <pre className="bg-muted overflow-x-auto rounded-md p-4 text-xs leading-relaxed">
            <code>{current.source}</code>
          </pre>
        </div>
      )}

      {tab === "registry" && (
        <div className="space-y-4">
          <div>
            <h3 className="mb-2 text-sm font-semibold">Registered providers</h3>
            <div className="border-border overflow-x-auto rounded-md border">
              <table className="w-full text-sm">
                <thead className="bg-muted">
                  <tr>
                    <th className="p-2 text-left">Service</th>
                    <th className="p-2 text-left">Registration</th>
                    <th className="p-2 text-left">Provider kind</th>
                    <th className="p-2 text-left">Lifetime</th>
                  </tr>
                </thead>
                <tbody>
                  {nodeRows.map((n) => (
                    <tr key={n.service} className="border-border border-t">
                      <td className="p-2 font-mono text-xs">{shortName(n.service)}</td>
                      <td className="p-2 font-mono text-xs">{n.registration}</td>
                      <td className="p-2">{n.provider}</td>
                      <td className="p-2">{n.lifetime}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
          <div>
            <h3 className="mb-2 text-sm font-semibold">Wired dependencies</h3>
            {edgeRows.length === 0 ? (
              <p className="text-muted-foreground text-sm">
                No Inject edges — every service here is a root or keyed factory.
              </p>
            ) : (
              <ul className="text-sm">
                {edgeRows.map((e, i) => (
                  <li key={i} className="font-mono text-xs">
                    {shortName(e.consumer)} → {e.dependency}
                    {e.relation === "alias" ? " (alias)" : ""} · {e.lifetime}
                  </li>
                ))}
              </ul>
            )}
          </div>
        </div>
      )}

      {tab === "graph" && (
        <div className="space-y-4">
          <div>
            <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
              <h3 className="text-sm font-semibold">
                <code className="bg-muted rounded px-1">mjdi.graph/1</code> JSON export
              </h3>
              <CopyButton
                text={JSON.stringify(current.graph, null, 2)}
                label="graph JSON"
              />
            </div>
            <pre className="bg-muted max-h-80 overflow-auto rounded-md p-4 text-xs">
              <code>{JSON.stringify(current.graph, null, 2)}</code>
            </pre>
          </div>
          <div>
            <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
              <h3 className="text-sm font-semibold">Graphviz DOT</h3>
              <CopyButton text={current.dot} label="DOT" />
            </div>
            <pre className="bg-muted max-h-80 overflow-auto rounded-md p-4 text-xs">
              <code>{current.dot}</code>
            </pre>
          </div>
        </div>
      )}

      {tab === "output" && (
        <div className="space-y-2">
          <div className="flex flex-wrap justify-between gap-2">
            <p className="text-muted-foreground text-sm">
              The exact printed output of{" "}
              <code className="bg-muted rounded px-1">{current.example}</code> on the
              release toolchain (the test runner pins these bytes).
            </p>
            <CopyButton text={current.output} label="output" />
          </div>
          <pre className="bg-muted overflow-x-auto rounded-md p-4 text-xs">
            <code>{current.output}</code>
          </pre>
        </div>
      )}

      {tab === "validation" && (
        <div className="space-y-4">
          <p className="text-muted-foreground text-sm">
            What the compiler does with a broken variant of this wiring: the fixture{" "}
            <code className="bg-muted rounded px-1">{current.validation.fixture}</code>{" "}
            <strong>must fail to compile</strong>, and the compiler output must contain
            the pinned fragment{" "}
            <code className="bg-muted rounded px-1">
              &quot;{current.validation.expected_fragment}&quot;
            </code>
            . The rejection below is the real compiler message captured at release time.
          </p>
          <div>
            <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
              <h3 className="text-sm font-semibold">The rejected variant</h3>
              <CopyButton text={current.validation.code} label="fixture" />
            </div>
            <pre className="bg-muted max-h-72 overflow-auto rounded-md p-4 text-xs">
              <code>{current.validation.code}</code>
            </pre>
          </div>
          <div>
            <h3 className="mb-2 text-sm font-semibold">
              The compiler&apos;s rejection
            </h3>
            <pre className="bg-muted max-h-72 overflow-auto rounded-md p-4 text-xs">
              <code>{current.validation.compiler_rejection}</code>
            </pre>
          </div>
        </div>
      )}
    </div>
  );
}
