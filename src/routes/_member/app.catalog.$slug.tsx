import { createFileRoute, Link } from "@tanstack/react-router";
import { STEPS } from "@/lib/model";
import { useMe, useModules } from "@/lib/api";
import { Empty, Load, Page, Panel } from "@/components/kit";
import { BookingForm } from "@/components/booking";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_member/app/catalog/$slug")({ component: Detail });
function Detail() {
  const { slug } = Route.useParams();
  const { data: me } = useMe();
  const q = useModules();
  return (
    <Load q={q}>
      {(ms) => {
        const m = ms.find((x) => x.slug === slug && x.status === "published");
        if (!m)
          return (
            <Page title="Not found">
              <Empty
                title="This isn't available"
                action={
                  <Button asChild>
                    <Link to="/app/catalog">See what is open</Link>
                  </Button>
                }
              />
            </Page>
          );
        return (
          <Page title={m.title} intro={m.summary}>
            <Panel title="How it works">
              <ol className="grid gap-5 sm:grid-cols-2 lg:grid-cols-4">
                {STEPS.map(([t, d], i) => (
                  <li key={t} className="border-t-2 border-primary pt-3 text-sm">
                    <p className="font-semibold">
                      {i + 1}. {t}
                    </p>
                    <p className="mt-1 text-muted-foreground">{d}</p>
                  </li>
                ))}
              </ol>
              <p className="mt-5 text-sm text-muted-foreground">
                {m.duration_minutes} minutes, {m.credits} credits. A bigger problem can take more
                than one session.
              </p>
            </Panel>
            {me?.kind === "professional" ? (
              <BookingForm
                target={{
                  title: m.title,
                  credits: m.credits,
                  minutes: m.duration_minutes,
                  software: m.software_options,
                  module: m.id,
                }}
              />
            ) : (
              <Empty title="Problems are brought by professionals" />
            )}
          </Page>
        );
      }}
    </Load>
  );
}
