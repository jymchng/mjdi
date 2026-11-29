/**
 * Tests for the P2-14 MCP tool logic (website/src/lib/mcp-tools.ts).
 *
 * Run with `bun test` from website/ — the module under test is
 * dependency-free on purpose, so these tests need no node_modules.
 * The Python tooling gate (tests/python/test_mcp_tools.py) shells out to
 * this suite when bun is available and records the result.
 */
import { describe, expect, test } from "bun:test";
import {
  lookupDiagnostics,
  lookupSymbol,
  pagesMentioning,
  searchExamples,
  extractReleaseNotes,
  validateGraph,
  GRAPH_MAX_BYTES,
  type CatalogEntry,
} from "../src/lib/mcp-tools";

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

const CATALOG = {
  count: 3,
  retired_ids: {
    "MJDI-E022": "Reserved during the P2 development cycle; never emitted.",
  },
  diagnostics: [
    {
      id: "MJDI-E001",
      title: "No provider registered",
      severity: "error",
      stage: "compile",
      cause: "The dependency is not registered.",
      message_pattern: "mjdi: no provider is registered",
    },
    {
      id: "MJDI-A001",
      title: "Inject marker read before resolution",
      severity: "error",
      stage: "abort",
      cause: "The application constructed a service directly.",
    },
    {
      id: "MJDI-R003",
      title: "Re-entrant resolution detected",
      severity: "runtime-error",
      stage: "runtime",
      cause: "A resolution re-entered the same service.",
    },
  ] as CatalogEntry[],
};

const GOOD_GRAPH = JSON.stringify({
  schema: "mjdi.graph/1",
  nodes: [
    {
      service: "Config",
      provider: "value",
      lifetime: "value",
      registration: "register_value[T]",
    },
    {
      service: "UserService",
      provider: "class",
      lifetime: "transient",
      registration: "register[T]",
    },
  ],
  edges: [
    {
      consumer: "UserService",
      dependency: "Config",
      relation: "inject",
      lifetime: "value",
      provider: "value",
      provided: true,
    },
  ],
});

const CYCLIC_GRAPH = JSON.stringify({
  schema: "mjdi.graph/1",
  nodes: [
    {
      service: "A",
      provider: "class",
      lifetime: "transient",
      registration: "register[T]",
    },
    {
      service: "B",
      provider: "class",
      lifetime: "transient",
      registration: "register[T]",
    },
  ],
  edges: [
    {
      consumer: "A",
      dependency: "B",
      relation: "inject",
      lifetime: "transient",
      provider: "class",
      provided: true,
    },
    {
      consumer: "B",
      dependency: "A",
      relation: "inject",
      lifetime: "transient",
      provider: "class",
      provided: true,
    },
  ],
});

// ---------------------------------------------------------------------------
// diagnostics_lookup
// ---------------------------------------------------------------------------

describe("lookupDiagnostics", () => {
  test("exact ID match (case-insensitive)", () => {
    const result = lookupDiagnostics(CATALOG, "mjdi-e001", "gen_diagnostics.py");
    expect(result.matches.length).toBe(1);
    expect(result.matches[0].id).toBe("MJDI-E001");
    expect(result.catalog_release).toBe("gen_diagnostics.py");
    expect(result.retired).toEqual({});
  });

  test("title/cause substring search", () => {
    const result = lookupDiagnostics(CATALOG, "re-entered", "x");
    expect(result.matches.length).toBe(1);
    expect(result.matches[0].id).toBe("MJDI-R003");
  });

  test("retired IDs are reported, never matched as entries", () => {
    const result = lookupDiagnostics(CATALOG, "MJDI-E022", "x");
    expect(result.matches.length).toBe(0);
    expect(result.retired["MJDI-E022"]).toContain("never emitted");
  });

  test("too-short queries are rejected", () => {
    expect(() => lookupDiagnostics(CATALOG, "e", "x")).toThrow("2 characters");
  });
});

// ---------------------------------------------------------------------------
// symbol_lookup
// ---------------------------------------------------------------------------

describe("lookupSymbol", () => {
  const API_REF = [
    "## Registration",
    "",
    "### register",
    "",
    "```mojo snippet",
    "Registry().register[T]()",
    "```",
    "",
    "### register_keyed",
    "",
    "Keyed registration. See also `register`.",
    "",
    "## Resolution",
    "",
    "### resolve",
    "",
    "Resolve a service.",
  ].join("\n");

  test("extracts the exact reference section", () => {
    const result = lookupSymbol(API_REF, "register_keyed", ["keyed-registrations"]);
    expect(result.found).toBe(true);
    expect(result.reference).toContain("Keyed registration");
    expect(result.reference).not.toContain("## Resolution");
    expect(result.mentioned_in).toEqual(["keyed-registrations"]);
  });

  test("section stops at the next ### heading", () => {
    const result = lookupSymbol(API_REF, "register", []);
    expect(result.reference).toContain("Registry().register[T]()");
    expect(result.reference).not.toContain("register_keyed");
  });

  test("unknown symbol reports not-found with mentions", () => {
    const result = lookupSymbol(API_REF, "nonexistent_fn", ["usage"]);
    expect(result.found).toBe(false);
    expect(result.reference).toBeNull();
    expect(result.mentioned_in).toEqual(["usage"]);
  });

  test("non-symbol input is rejected", () => {
    expect(() => lookupSymbol(API_REF, "not a symbol!", [])).toThrow("plausible");
  });

  test("pagesMentioning matches whole words", () => {
    const docs = [
      { slug: "a", content: "uses register here" },
      { slug: "b", content: "registered is a different word" },
    ];
    expect(pagesMentioning(docs, "register")).toEqual(["a"]);
  });
});

// ---------------------------------------------------------------------------
// example_search
// ---------------------------------------------------------------------------

describe("searchExamples", () => {
  const EXAMPLES = [
    {
      name: "basic_wiring",
      description: "The smallest complete wiring",
      content:
        "def main():\n    var app = Container[registry]()\n    app.resolve[UserService]()",
    },
    {
      name: "scoped_sessions",
      description: "Session lifetime in a scope",
      content:
        "def main():\n    var scope = app.create_scope()\n    scope.resolve[Session]()",
    },
  ];

  test("matches content with line numbers", () => {
    const hits = searchExamples(EXAMPLES, "resolve[Session]");
    expect(hits.length).toBe(1);
    expect(hits[0].name).toBe("scoped_sessions");
    expect(hits[0].matched_lines[0].line).toBe(3);
  });

  test("matches descriptions too", () => {
    const hits = searchExamples(EXAMPLES, "smallest complete");
    expect(hits.length).toBe(1);
    expect(hits[0].name).toBe("basic_wiring");
    expect(hits[0].matched_lines.length).toBe(0);
  });

  test("is a plain substring, not regex", () => {
    // A regex metacharacter must behave literally.
    const hits = searchExamples(EXAMPLES, "scope[");
    expect(hits.length).toBe(0);
  });

  test("too-short queries are rejected", () => {
    expect(() => searchExamples(EXAMPLES, "a")).toThrow("2 characters");
  });
});

// ---------------------------------------------------------------------------
// release_notes_lookup
// ---------------------------------------------------------------------------

describe("extractReleaseNotes", () => {
  const CHANGELOG = [
    "# Changelog",
    "",
    "## 0.10.0 — the P2 enhancements",
    "",
    "Added keyed registrations.",
    "",
    "## 0.9.0 — the P0 hardening",
    "",
    "Added stable IDs.",
  ].join("\n");

  test("extracts one version's section", () => {
    const notes = extractReleaseNotes(CHANGELOG, "0.10.0");
    expect(notes).toContain("Added keyed registrations.");
    expect(notes).not.toContain("0.9.0");
  });

  test("returns null for unknown versions", () => {
    expect(extractReleaseNotes(CHANGELOG, "9.9.9")).toBeNull();
  });
});

// ---------------------------------------------------------------------------
// graph_validate
// ---------------------------------------------------------------------------

describe("validateGraph", () => {
  test("accepts a well-formed mjdi.graph/1 export", () => {
    const result = validateGraph(GOOD_GRAPH);
    expect(result.valid).toBe(true);
    expect(result.format).toBe("mjdi.graph/1");
    expect(result.node_count).toBe(2);
    expect(result.edge_count).toBe(1);
    expect(result.services).toEqual(["Config", "UserService"]);
    expect(result.problems.length).toBe(0);
    expect(result.cycles.length).toBe(0);
  });

  test("detects cycles in the edge set", () => {
    const result = validateGraph(CYCLIC_GRAPH);
    expect(result.cycles.length).toBeGreaterThan(0);
    expect(result.cycles[0][0]).toBe("A");
    expect(result.cycles[0].at(-1)).toBe("A");
  });

  test("rejects unknown service references", () => {
    const bad = JSON.stringify({
      schema: "mjdi.graph/1",
      nodes: [
        {
          service: "A",
          provider: "class",
          lifetime: "transient",
          registration: "register[T]",
        },
      ],
      edges: [
        {
          consumer: "A",
          dependency: "Ghost",
          relation: "inject",
          lifetime: "transient",
          provider: "class",
          provided: true,
        },
      ],
    });
    const result = validateGraph(bad);
    expect(result.valid).toBe(false);
    expect(
      result.problems.some((p) => p.message.includes("unknown service 'Ghost'"))
    ).toBe(true);
  });

  test("rejects a wrong schema string", () => {
    const bad = JSON.stringify({ schema: "other.graph/9", nodes: [], edges: [] });
    const result = validateGraph(bad);
    expect(result.valid).toBe(false);
    expect(result.problems[0].path).toBe("schema");
  });

  test("rejects malformed JSON with the parse error", () => {
    expect(() => validateGraph("{not json")).toThrow("not valid JSON");
  });

  test("validates DOT structurally", () => {
    const dot = 'digraph deps {\n  "A" -> "B";\n}\n';
    const result = validateGraph(dot);
    expect(result.format).toBe("dot");
    expect(result.valid).toBe(true);
    expect(result.edge_count).toBe(1);
  });

  test("flags unbalanced DOT braces", () => {
    const result = validateGraph('digraph deps {\n  "A" -> "B";\n');
    expect(result.valid).toBe(false);
    expect(result.problems[0].message).toContain("unbalanced braces");
  });

  test("rejects unknown formats", () => {
    const result = validateGraph("hello world this is not a graph");
    expect(result.format).toBe("unknown");
    expect(result.valid).toBe(false);
  });

  test("enforces the size cap", () => {
    const huge = "x".repeat(GRAPH_MAX_BYTES + 1);
    expect(() => validateGraph(huge)).toThrow("too large");
    // A cap-sized artifact passes the size gate (fails on format, not size).
    const atCap = JSON.stringify({
      schema: "mjdi.graph/1",
      nodes: [],
      edges: [],
      pad: "y".repeat(GRAPH_MAX_BYTES - 80),
    });
    const result = validateGraph(atCap);
    expect(result.format).toBe("mjdi.graph/1");
  });
});
