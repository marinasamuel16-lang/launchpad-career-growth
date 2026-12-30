import { createFileRoute, Link } from "@tanstack/react-router";
import { useMe, useModules } from "@/lib/api";
import { Empty, Load, Page, Panel, Tags } from "@/components/kit";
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
            <Page title="Module not found">
              <Empty
                title="This module isn't available"
                action={
                  <Button asChild>
                    <Link to="/app/catalog">See all modules</Link>
                  </Button>
                }
              />
            </Page>
          );
        const v = m.module_versions?.find((x) => x.is_current);
        return (
          <Page title={m.title} intro={m.summary}>
            <Panel>
              <div className="grid gap-8 md:grid-cols-[1.5fr_1fr]">
                <div>
                  <h2 className="font-semibold">You will be able to</h2>
                  <ul className="mt-3 list-disc space-y-1.5 pl-5">
                    {m.objectives.map((o) => (
                      <li key={o}>{o}</li>
                    ))}
                  </ul>
                  <p className="mt-4 text-sm text-muted-foreground">
                    You bring the task or problem. Your instructor teaches the skill that solves it,
                    until you can do it again on your own.
                  </p>
                </div>
                <dl className="space-y-4 text-sm">
                  <div>
                    <dt className="text-muted-foreground">Length</dt>
                    <dd className="font-medium">
                      {m.duration_minutes} minutes, {m.credits} credits
                    </dd>
                  </div>
                  <div>
                    <dt className="text-muted-foreground">Level</dt>
                    <dd className="font-medium">{m.skill_level}</dd>
                  </div>
                  <div>
                    <dt className="text-muted-foreground">For</dt>
                    <dd className="font-medium">{m.audience}</dd>
                  </div>
                  <div>
                    <dt className="mb-1.5 text-muted-foreground">Works with</dt>
                    <dd>
                      <Tags items={m.software_options} />
                    </dd>
                  </div>
                  {v && (
                    <div>
                      <dt className="text-muted-foreground">Objectives version</dt>
                      <dd className="font-medium">
                        {v.version}
                        {v.version.startsWith("0") ? ", pilot draft" : ""}
                      </dd>
                    </div>
                  )}
                </dl>
              </div>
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
              <Empty title="Sessions are booked by professionals" />
            )}
          </Page>
        );
      }}
    </Load>
  );
}
