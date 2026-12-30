import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { db } from "@/integrations/supabase/client";
import { useMe, useRows } from "@/lib/api";
import { date, label, money } from "@/lib/format";
import { Empty, Load, Page, Stats, Status, Table } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { PrepDialog } from "@/components/forms";

export type Pay = {
  id: string;
  instructor_id: string;
  booking_id: string | null;
  kind: string;
  minutes: number;
  rate_cents: number;
  amount_cents: number;
  status: string;
  note: string;
  payment_reference: string | null;
  paid_at: string | null;
  created_at: string;
};
export const Route = createFileRoute("/_member/app/earnings")({ component: Earnings });
function Earnings() {
  const { data: me } = useMe();
  const [log, setLog] = useState(false);
  const q = useRows<Pay[]>(["earnings", me!.id], () =>
    db()
      .from("compensation_entries")
      .select("*")
      .eq("instructor_id", me!.id)
      .neq("status", "void")
      .order("created_at", { ascending: false }),
  );
  return (
    <Page
      title="Earnings"
      intro="Estimates become final only when LaunchPad approves them."
      action={
        me!.instructor === "approved" && (
          <Button variant="outline" onClick={() => setLog(true)}>
            Log preparation
          </Button>
        )
      }
    >
      <Load q={q}>
        {(es) => {
          const sum = (s: string) =>
              es.filter((e) => e.status === s).reduce((n, e) => n + e.amount_cents, 0),
            hrs = (k: string) =>
              (es.filter((e) => e.kind === k).reduce((n, e) => n + e.minutes, 0) / 60).toFixed(1);
          return (
            <>
              <Stats
                items={[
                  {
                    label: "Estimated",
                    value: money(sum("estimated")),
                    note: "Includes upcoming sessions",
                  },
                  { label: "Approved", value: money(sum("approved")), note: "Waiting for payment" },
                  { label: "Paid", value: money(sum("paid")) },
                  {
                    label: "Hours",
                    value: hrs("teaching"),
                    note: `Plus ${hrs("preparation")} of preparation`,
                  },
                ]}
              />
              {es.length === 0 ? (
                <Empty title="Nothing here yet">
                  Pay appears when you accept a session or log preparation.
                </Empty>
              ) : (
                <Table
                  caption="Earnings"
                  head={["Date", "For", "Type", "Minutes", "Rate", "Amount", "Status"]}
                >
                  {es.map((e) => (
                    <tr key={e.id}>
                      <td className="whitespace-nowrap">{date(e.created_at)}</td>
                      <td>{e.note}</td>
                      <td>{label(e.kind)}</td>
                      <td>{e.minutes}</td>
                      <td>{money(e.rate_cents)}</td>
                      <td className="font-medium">{money(e.amount_cents)}</td>
                      <td>
                        <Status s={e.status} />
                      </td>
                    </tr>
                  ))}
                </Table>
              )}
            </>
          );
        }}
      </Load>
      {log && <PrepDialog booking={null} onClose={() => setLog(false)} />}
    </Page>
  );
}
