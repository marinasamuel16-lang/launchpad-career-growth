import { createFileRoute, Link } from "@tanstack/react-router";
import { useModules } from "@/lib/api";
import { Empty, Load, Page } from "@/components/kit";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_member/app/catalog/")({ component: Catalog });
function Catalog() {
  const q = useModules();
  return (
    <Page
      title="Learn"
      intro="Live, one-to-one sessions that fit your level and your company's approved software."
      action={
        <Button asChild variant="outline">
          <Link to="/app/requests">Request another skill</Link>
        </Button>
      }
    >
      <Load q={q}>
        {(ms) => {
          const live = ms.filter((m) => m.status === "published");
          return live.length === 0 ? (
            <Empty title="No modules are open yet" />
          ) : (
            <ul className="grid gap-6 lg:grid-cols-2">
              {live.map((m) => (
                <li key={m.id} className="flex flex-col rounded-xl border bg-card p-6">
                  <h2 className="text-xl font-semibold">{m.title}</h2>
                  <p className="tnum mt-1 text-sm text-muted-foreground">
                    {m.duration_minutes} minutes, {m.credits} credits. {m.skill_level}.
                  </p>
                  <p className="mb-6 mt-4">{m.summary}</p>
                  <Button asChild className="mt-auto self-start">
                    <Link to="/app/catalog/$slug" params={{ slug: m.slug }}>
                      See details and book<span className="sr-only">: {m.title}</span>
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
