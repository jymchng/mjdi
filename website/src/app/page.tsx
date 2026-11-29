import Link from "next/link";
import {
  ArrowRight,
  Blocks,
  BookCopy,
  GitBranch,
  Layers,
  ScanSearch,
  ShieldCheck,
  TerminalSquare,
  Trash2,
} from "lucide-react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from "@/components/ui/card";
import { Markdown } from "@/components/markdown";
import { McpPlayground } from "@/components/site/mcp-playground";
import { StatsStrip } from "@/components/site/stats-strip";
import { LATEST_DOC_VERSION, MJDI_VERSION } from "@/lib/docs-versions";

const FEATURES = [
  {
    icon: Blocks,
    title: "Type-declared dependencies",
    description:
      "Services declare what they need with Inject[T] members. The dependency graph is written down in your types, not inferred from magic strings.",
  },
  {
    icon: ShieldCheck,
    title: "Compile-time validation",
    description:
      "Missing providers, circular dependencies, duplicate registrations and scope violations are rejected by the compiler before your program ever runs.",
  },
  {
    icon: Layers,
    title: "Four provider kinds",
    description:
      "Class providers via Injectable, value providers for constants, factory providers for functions, and alias providers for indirection.",
  },
  {
    icon: GitBranch,
    title: "Singleton, transient, scoped",
    description:
      "Every binding has an explicit lifetime: cached singletons, fresh transients, and scoped instances with create_scope()/close_scope().",
  },
  {
    icon: ScanSearch,
    title: "Precise diagnostics",
    description:
      "Every compile error names the dependency, the consumer, the missing provider and the full dependency path that led there.",
  },
  {
    icon: Trash2,
    title: "Ownership-aware",
    description:
      "Built for Mojo's value semantics: immutable registry references, explicit release, and no hidden shared mutable state.",
  },
  {
    icon: BookCopy,
    title: "Versioned, copyable docs",
    description: `Every page lives at a versioned URL (/docs/${LATEST_DOC_VERSION}/…) and is copyable as raw markdown — one click for humans, plain HTTP for agents. Archived releases stay frozen.`,
  },
];

const QUICKSTART_MD = `Install Mojo 1.2.0, drop the \`mjdi\` package next to your source, and wire your first application:

\`\`\`mojo
from mjdi import Container, Inject, Injectable, Registry

struct MessageRenderer(Injectable):
    def render(self, name: String) -> String:
        return String("Hello, ") + name + String("!")

struct GreetingService(Injectable):
    var renderer: Inject[MessageRenderer]

    def greet(self, name: String) -> String:
        return self.renderer.value().render(name)

def main() raises:
    comptime app_registry = (
        Registry()
        .register[MessageRenderer]()
        .register[GreetingService]()
    )
    var app = Container[type_of(app_registry)]()
    var service = app.resolve[GreetingService]()
    print(service.greet("mojo"))
\`\`\`

If a provider is missing — say you delete \`.register[MessageRenderer]()\` — the program **no longer compiles**: the diagnostic names the missing provider, the consumer \`GreetingService\` and how to fix it.`;

const MCP_CONFIG_MD = `Point any MCP-capable client at the endpoint:

\`\`\`json
{
  "mcpServers": {
    "mjdi-docs": {
      "type": "http",
      "url": "https://your-host/api/mcp"
    }
  }
}
\`\`\`

The server is stateless and read-only. It exposes **tools** (\`list_doc_versions\`, \`list_docs\`, \`get_doc\`, \`search_docs\`, \`get_quickstart\`, \`get_api_reference\`, \`get_changelog\`, \`list_examples\`, \`get_example\` — each documentation tool accepts an optional \`version\` argument) and **resources** (\`mjdi://docs/<version>/<slug>\`), so coding agents can pull accurate mjdi documentation — including compile-fail and crash-test behavior — straight from the repository markdown. Prefer plain HTTP? Every page is raw markdown at \`/api/docs/${LATEST_DOC_VERSION}/<page>.md\`. See the [MCP server docs](/docs/${LATEST_DOC_VERSION}/mcp-server) and the [website docs](/docs/${LATEST_DOC_VERSION}/docs-website).`;

export default function Home() {
  return (
    <div className="flex flex-col">
      {/* Hero */}
      <section className="border-border border-b bg-gradient-to-b from-orange-500/5 via-transparent to-transparent">
        <div className="mx-auto flex max-w-7xl flex-col items-start gap-6 px-4 py-12 sm:px-6 md:py-28">
          <div className="flex flex-wrap items-center gap-2">
            <Badge variant="secondary" className="font-mono">
              Mojo 1.2.0
            </Badge>
            <Badge variant="secondary" className="font-mono">
              v{MJDI_VERSION}
            </Badge>
            <Badge variant="outline">compile-time first</Badge>
          </div>
          <h1 className="max-w-3xl text-3xl font-bold tracking-tight sm:text-5xl">
            Dependency injection for{" "}
            <span className="text-orange-600 dark:text-orange-400">Mojo</span> that
            fails at compile time, not in production.
          </h1>
          <p className="text-muted-foreground max-w-2xl text-lg leading-8">
            mjdi validates your whole dependency graph while the compiler runs — missing
            providers, cycles, duplicates and scope mismatches become compile errors
            with actionable diagnostics. At runtime, a{" "}
            <code className="bg-muted rounded px-1.5 py-0.5 text-sm">Container</code>{" "}
            resolves cached singletons, fresh transients and scoped instances.
          </p>
          <div className="flex flex-wrap gap-3">
            <Button asChild size="lg" className="gap-2">
              <Link href={`/docs/${LATEST_DOC_VERSION}/getting-started`}>
                Get started
                <ArrowRight className="size-4" />
              </Link>
            </Button>
            <Button asChild size="lg" variant="outline">
              <Link href={`/docs/${LATEST_DOC_VERSION}`}>Browse the docs</Link>
            </Button>
            <Button asChild size="lg" variant="ghost">
              <a href="#mcp" className="gap-2">
                <TerminalSquare className="size-4" />
                MCP endpoint
              </a>
            </Button>
          </div>
          <StatsStrip />
        </div>
      </section>

      {/* Features */}
      <section className="mx-auto w-full max-w-7xl px-4 py-10 sm:px-6 md:py-16">
        <h2 className="text-2xl font-semibold tracking-tight">
          Everything checked before <code className="font-mono text-xl">main()</code>{" "}
          runs
        </h2>
        <p className="text-muted-foreground mt-2 max-w-2xl">
          mjdi keeps registration and validation entirely at compile time, and does
          exactly one runtime job: constructing and caching your objects.
        </p>
        <div className="mt-8 grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
          {FEATURES.map((feature) => (
            <Card key={feature.title} className="p-6">
              <CardHeader className="p-0">
                <feature.icon className="size-6 text-orange-600 dark:text-orange-400" />
                <CardTitle className="mt-3 text-base">{feature.title}</CardTitle>
                <CardDescription className="mt-1.5 leading-6">
                  {feature.description}
                </CardDescription>
              </CardHeader>
              <CardContent className="p-0" />
            </Card>
          ))}
        </div>
      </section>

      {/* Quickstart */}
      <section className="border-border bg-muted/30 border-y">
        <div className="mx-auto grid max-w-7xl gap-8 px-4 py-10 sm:px-6 md:py-16 lg:grid-cols-[1fr_1.2fr] lg:items-start [&>*]:min-w-0">
          <div className="space-y-4">
            <h2 className="text-2xl font-semibold tracking-tight">
              Wire an application in three lines
            </h2>
            <p className="text-muted-foreground leading-7">
              Declare dependencies with{" "}
              <code className="bg-muted rounded px-1.5 py-0.5 text-sm">Inject[T]</code>{" "}
              members, build an immutable{" "}
              <code className="bg-muted rounded px-1.5 py-0.5 text-sm">Registry</code>{" "}
              by chaining{" "}
              <code className="bg-muted rounded px-1.5 py-0.5 text-sm">
                register[T]()
              </code>{" "}
              calls, and hand it to a{" "}
              <code className="bg-muted rounded px-1.5 py-0.5 text-sm">Container</code>.
              The graph is validated when the container alias is defined — miswiring
              never reaches runtime.
            </p>
            <Button asChild variant="outline" className="gap-2">
              <Link href={`/docs/${LATEST_DOC_VERSION}/tutorial`}>
                Follow the full tutorial
                <ArrowRight className="size-4" />
              </Link>
            </Button>
          </div>
          <Markdown content={QUICKSTART_MD} />
        </div>
      </section>

      {/* MCP endpoint */}
      <section
        id="mcp"
        className="mx-auto w-full max-w-7xl scroll-mt-20 px-4 py-10 sm:px-6 md:py-16"
      >
        <div className="mb-8 space-y-3">
          <Badge variant="secondary" className="font-mono">
            Model Context Protocol
          </Badge>
          <h2 className="text-2xl font-semibold tracking-tight">
            An MCP endpoint for agents:{" "}
            <code className="font-mono text-xl">/api/mcp</code>
          </h2>
          <p className="text-muted-foreground max-w-3xl leading-7">
            The website exposes the mjdi documentation and example sources over the
            Model Context Protocol (Streamable HTTP, JSON-RPC 2.0). Wire it into your
            editor or agent and the docs travel with the tools.
          </p>
        </div>
        <div className="grid gap-6 lg:grid-cols-[1.1fr_1fr] lg:items-start [&>*]:min-w-0">
          <McpPlayground />
          <Markdown content={MCP_CONFIG_MD} />
        </div>
      </section>
    </div>
  );
}
