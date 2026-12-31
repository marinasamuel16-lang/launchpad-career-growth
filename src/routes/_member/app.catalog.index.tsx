import { createFileRoute, Link } from "@tanstack/react-router";
import { useModules } from "@/lib/api";
import { Empty, Load, Page } from "@/components/kit";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_member/app/catalog/")({ component: Catalog });
function Catalog() {
  const q = useModules();
  return (
    <Page
      title="Bring a problem"
      intro="A student solves it with tools your company allows, then teaches you how they did it. Pick the kind that fits best."
      action={
        <Button asChild variant="outline">
          <Link to="/app/requests">Mine doesn't fit these</Link>
        </Button>
      }
    >
      <Load q={q}>
        {(ms) => {
          const live = ms.filter((m) => m.status === "published");
          return live.length === 0 ? (
            <Empty title="Nothing is open yet" />
          ) : (
            <ul className="grid gap-6 lg:grid-cols-2">
              {live.map((m) => (
                <li key={m.id} className="flex flex-col rounded-xl border bg-card p-6">
                  <h2 className="text-xl font-semibold">{m.title}</h2>
                  <p className="tnum mt-1 text-sm text-muted-foreground">
                    {m.duration_minutes} minutes, {m.credits} credits.
                  </p>
                  <p className="mt-4">{m.summary}</p>
                  <p className="mt-4 text-sm font-medium">Problems like</p>
                  <ul className="mb-6 mt-1 list-disc space-y-0.5 pl-5 text-sm">
                    {m.objectives.map((o) => (
                      <li key={o}>{o}</li>
                    ))}
                  </ul>
                  <Button asChild className="mt-auto self-start">
                    <Link to="/app/catalog/$slug" params={{ slug: m.slug }}>
                      Bring a problem<span className="sr-only">: {m.title}</span>
                    </Link>
                  </Button>
                </li>
              ))}
            </ul>
          );
        }}
      </Load>
    </Page>
  );
}
