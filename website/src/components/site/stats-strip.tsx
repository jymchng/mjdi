"use client";

import { useQuery } from "@tanstack/react-query";
import { BookOpen, FlaskConical, Package } from "lucide-react";
import { MJDI_VERSION } from "@/lib/docs-versions";

interface ApiDocsResponse {
  totalDocs: number;
  totalExamples: number;
}

/**
 * Live statistics strip on the landing page. Numbers come from /api/docs
 * (which reads the repository docs set at request time) via TanStack Query.
 */
export function StatsStrip() {
  const { data, isLoading, isError } = useQuery<ApiDocsResponse>({
    queryKey: ["docs-meta"],
    queryFn: async () => {
      const res = await fetch("/api/docs");
      if (!res.ok) throw new Error("Failed to load documentation metadata");
      return res.json();
    },
  });

  const stats = [
    {
      icon: BookOpen,
      label: "documentation pages",
      value: data?.totalDocs,
    },
    {
      icon: FlaskConical,
      label: "example applications",
      value: data?.totalExamples,
    },
    {
      icon: Package,
      label: "release",
      value: MJDI_VERSION,
    },
  ];

  return (
    <dl className="flex flex-wrap items-center gap-x-8 gap-y-3 text-sm">
      {stats.map((stat) => (
        <div key={stat.label} className="flex items-center gap-2">
          <stat.icon className="size-4 text-orange-600 dark:text-orange-400" />
          <dt className="text-muted-foreground">{stat.label}:</dt>
          <dd className="font-semibold">
            {isLoading ? (
              <span className="bg-muted inline-block h-4 w-6 animate-pulse rounded" />
            ) : isError ? (
              "—"
            ) : (
              stat.value
            )}
          </dd>
        </div>
      ))}
    </dl>
  );
}
