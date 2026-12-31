import { createFileRoute, Link } from "@tanstack/react-router";
import { db } from "@/integrations/supabase/client";
import { useMe, useRows, type Me } from "@/lib/api";
import { money } from "@/lib/format";
import { Empty, Load, Page, Panel, Stats } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { SessionList, upcoming, useBookings } from "@/components/sessions";

export const Route = createFileRoute("/_member/app/")({ component: Home });
function Home() {
  const { data: me } = useMe();
  if (!me) return null;
  return (
    <Page
      title={`Hello, ${me.full_name.split(" ")[0]}`}
      intro={
        me.kind === "eic"
          ? "Your problems to solve and career conversations at a glance."
          : "Your problems and sessions at a glance."
      }
      action={
        me.kind === "professional" && me.org?.status === "approved" ? (
          <Button asChild>
            <Link to="/app/catalog">Bring a problem</Link>
          </Button>
        ) : undefined
      }
    >
      <NextStep me={me} />
      {me.kind === "eic"
        ? me.instructor === "approved" && <Teaching me={me} />
        : me.org && <Learning me={me} org={me.org.id} />}
      <Coming me={me} />
    </Page>
  );
}
function NextStep({ me }: { me: Me }) {
  const step =
    me.kind === "eic"
      ? {
          none: [
            "Apply to solve problems",
            "Share your resume, your projects and what you are good at. Once approved, you qualify in an area and set your hours.",
            "/app/teach",
            "Start application",
          ],
          submitted: [
            "Your application is with us",
            "You can browse mentors while you wait.",
            "/app/mentoring",
            "Browse professionals",
          ],
          rejected: [
            "Your application was not approved this time",
            "You can read the note and apply again.",
            "/app/teach",
            "See details",
          ],
          approved: null,
        }[me.instructor]
      : !me.org
        ? [
            "Join or set up a company workspace",
            "Sessions use company credits. Open the invitation link from your administrator, or create a workspace if you run this for your company.",
            "/app/company",
            "Set up a workspace",
          ]
        : me.org.status === "pending"
          ? [
              "Your workspace is waiting for approval",
              "LaunchPad reviews every new company. You can set your digital limits in the meantime.",
              "/app/company",
              "Set digital limits",
            ]
          : null;
  if (!step) return null;
  return (
    <section className="flex flex-wrap items-center justify-between gap-4 rounded-xl bg-accent p-5 sm:p-6">
      <div className="max-w-xl">
        <h2 className="font-semibold">{step[0]}</h2>
        <p className="mt-1 text-sm text-muted-foreground">{step[1]}</p>
      </div>
      <Button asChild>
        <Link to={step[2]}>{step[3]}</Link>
      </Button>
    </section>
  );
}
function Learning({ me, org }: { me: Me; org: string }) {
  const acct = useRows<{ available: number }[]>(["credit_accounts", org], () =>
    db().from("credit_accounts").select("available").eq("org_id", org),
  );
  const q = useBookings(me.id);
  return (
    <Load q={q}>
      {(bs) => {
        const mine = bs.filter((b) => b.learner_id === me.id && b.status === "completed");
        return (
          <Stats
            items={[
              {
                label: "Company credits available",
                value: acct.data?.[0]?.available ?? "…",
                note:
                  me.org?.credit_limit != null
                    ? `Your share: up to ${me.org.credit_limit}`
                    : undefined,
              },
              { label: "Sessions completed", value: mine.length },
              {
                label: "Hours of sessions",
                value: mine.reduce(
                  (n, b) => n + (Date.parse(b.ends_at) - Date.parse(b.starts_at)) / 36e5,
                  0,
                ),
              },
              {
                label: "Upcoming",
                value: bs.filter((b) => ["requested", "confirmed"].includes(b.status)).length,
              },
            ]}
          />
        );
      }}
    </Load>
  );
}
function Teaching({ me }: { me: Me }) {
  const pay = useRows<{ amount_cents: number; minutes: number; status: string; kind: string }[]>(
    ["pay", me.id],
    () =>
      db()
        .from("compensation_entries")
        .select("amount_cents,minutes,status,kind")
        .eq("instructor_id", me.id),
  );
  const sum = (s: string) =>
    (pay.data ?? []).filter((e) => e.status === s).reduce((n, e) => n + e.amount_cents, 0);
  return (
    <Load q={pay}>
      {() => (
        <Stats
          items={[
            {
              label: "Estimated earnings",
              value: money(sum("estimated")),
              note: "Not yet approved",
            },
            { label: "Approved", value: money(sum("approved")), note: "Waiting for payment" },
            { label: "Paid", value: money(sum("paid")) },
            {
              label: "Paid or approved hours",
              value: (
                (pay.data ?? [])
                  .filter((e) => ["approved", "paid"].includes(e.status))
                  .reduce((n, e) => n + e.minutes, 0) / 60
              ).toFixed(1),
            },
          ]}
        />
      )}
    </Load>
  );
}
function Coming({ me }: { me: Me }) {
  const q = useBookings(me.id);
  return (
    <Panel
      title="Next sessions"
      className="border-0 bg-transparent p-0 sm:p-0"
      action={
        <Link
          to="/app/sessions"
          className="text-sm font-medium text-primary underline-offset-4 hover:underline"
        >
          All sessions
        </Link>
      }
    >
      <Load q={q}>
        {(bs) => {
          const u = upcoming(bs).slice(0, 5);
          return u.length ? (
            <SessionList items={u} me={me.id} />
          ) : (
            <Empty title="Nothing scheduled">
              {me.kind === "eic"
                ? "New problems will appear here."
                : "Sessions you book will appear here."}
            </Empty>
          );
        }}
      </Load>
    </Panel>
  );
}
