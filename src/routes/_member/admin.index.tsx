import { createFileRoute, Link } from "@tanstack/react-router";
import { useRpc } from "@/lib/api";
import { money } from "@/lib/format";
import { Load, Page, Panel, Stats } from "@/components/kit";
import { usePeriod } from "@/components/report";

type M = Record<string, number | null> & { compensation_by_status: Record<string, number> };
export const Route = createFileRoute("/_member/admin/")({ component: Overview });
function Overview() {
  const { args, picker } = usePeriod(30);
  const q = useRpc<M>("founder_metrics", args);
  return (
    <Page
      title="Overview"
      intro="Everything here comes from recorded activity in the period you choose."
      action={picker}
    >
      <Load q={q}>
        {(m) => {
          const n = (k: string) => m[k] ?? 0,
            usd = (k: string) => money(Number(n(k)));
          const todo = (
            [
              ["companies_pending", "companies to approve", "/admin/companies"],
              ["applications_waiting", "instructor applications", "/admin/instructors"],
              ["qualifications_waiting", "practice lessons to score", "/admin/instructors"],
              ["needs_resolution", "sessions to resolve", "/admin/sessions"],
              ["open_incidents", "open incidents", "/admin/incidents"],
              ["purchases_waiting", "credit orders to process", "/admin/credits"],
              ["requests_waiting", "custom requests", "/admin/requests"],
              ["leads_new", "new pilot inquiries", "/admin/leads"],
            ] as const
          ).filter(([k]) => n(k) > 0);
          const by = m.compensation_by_status;
          return (
            <>
              <Panel title="Needs you">
                {todo.length ? (
                  <ul className="grid gap-2 sm:grid-cols-2 lg:grid-cols-4">
                    {todo.map(([k, t, to]) => (
                      <li key={k}>
                        <Link to={to} className="block rounded-lg border p-4 hover:border-primary">
                          <span className="tnum text-2xl font-semibold">{n(k)}</span>
                          <span className="block text-sm text-muted-foreground">{t}</span>
                        </Link>
                      </li>
                    ))}
                  </ul>
                ) : (
                  <p className="text-muted-foreground">Nothing is waiting for you.</p>
                )}
              </Panel>
              <section>
                <h2 className="mb-3 text-lg font-semibold">Activity</h2>
                <Stats
                  items={[
                    {
                      label: "Active companies",
                      value: n("companies"),
                      note: "Approved, all time",
                    },
                    { label: "Active professionals", value: n("active_professionals") },
                    {
                      label: "Qualified instructors",
                      value: n("approved_instructors"),
                      note: "All time",
                    },
                    {
                      label: "Sessions completed",
                      value: n("sessions_completed"),
                      note: `${n("teaching_hours")} teaching hours`,
                    },
                    { label: "Credits purchased", value: n("credits_purchased") },
                    { label: "Credits redeemed", value: n("credits_redeemed") },
                    {
                      label: "Credits outstanding",
                      value: n("credits_outstanding"),
                      note: "Now, still owed to companies",
                    },
                    {
                      label: "Repeat learners",
                      value: `${n("repeat_learners")} of ${n("learners")}`,
                      note: "More than one completed session",
                    },
                    {
                      label: "Learner rating",
                      value: m.learner_rating ?? "None yet",
                      note: "Of 5",
                    },
                    {
                      label: "Instructor rating",
                      value: m.instructor_rating ?? "None yet",
                      note: "Of 5",
                    },
                    {
                      label: "Skills check average",
                      value: m.post_average === null ? "None yet" : `${m.post_average}%`,
                      note:
                        m.pre_average === null ? undefined : `${m.pre_average}% before sessions`,
                    },
                    {
                      label: "Career conversations",
                      value: n("mentorship_completed"),
                      note: `${n("mentorship_requests")} requested`,
                    },
                  ]}
                />
              </section>
              <div className="grid gap-6 lg:grid-cols-2">
                <Panel title="Money received" note="Cash is not the same as earned revenue.">
                  <Lines
                    rows={[
                      ["Cash collected", usd("cash_collected_cents")],
                      ["Invoiced, not yet paid (now)", usd("invoiced_unpaid_cents")],
                      ["Unused credits, not earned (now)", usd("unearned_cents")],
                    ]}
                  />
                </Panel>
                <Panel
                  title="Pilot contribution"
                  note="Earned from used credits, less the cost of delivering them. Not a full profit statement."
                >
                  <Lines
                    rows={[
                      ["Earned from used credits", usd("earned_cents")],
                      ["Instructor pay", `−${usd("compensation_cents")}`],
                      ["Direct delivery expenses", `−${usd("expenses_cents")}`],
                      ["Assumed admin cost of sessions", `−${usd("admin_cost_cents")}`],
                    ]}
                    total={["Contribution", usd("contribution_cents")]}
                  />
                </Panel>
              </div>
              <Panel title="Instructor pay in this period">
                <Lines
                  rows={["estimated", "approved", "paid"].map(
                    (s) => [s[0].toUpperCase() + s.slice(1), money(by[s] ?? 0)] as [string, string],
                  )}
                />
              </Panel>
              <p className="text-sm text-muted-foreground">
                Change the pay rate and admin cost assumption in{" "}
                <Link to="/admin/settings" className="text-primary underline">
                  Settings
                </Link>
                .
              </p>
            </>
          );
        }}
      </Load>
    </Page>
  );
}
const Lines = ({ rows, total }: { rows: [string, string][]; total?: [string, string] }) => (
  <dl className="tnum divide-y">
    {[...rows, ...(total ? [total] : [])].map(([k, v]) => (
      <div
        key={k}
        className={"flex justify-between gap-4 py-2.5 " + (total?.[0] === k ? "font-semibold" : "")}
      >
        <dt>{k}</dt>
        <dd className="whitespace-nowrap">{v}</dd>
      </div>
    ))}
  </dl>
);
