import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { db } from "@/integrations/supabase/client";
import { rpc, useRows, type Person } from "@/lib/api";
import { csv, date, downloadFile, label, money, plural } from "@/lib/format";
import { FormModal } from "@/components/forms";
import { Empty, Field, Load, Page, Status, Table, Tabs } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import type { Pay } from "./app.earnings";
type Row = Pay & { person: Person | null; bookings: { status: string } | null };
type S = "estimated" | "approved" | "paid" | "void";
export const Route = createFileRoute("/_member/admin/pay")({ component: PayPage });
function PayPage() {
  const [tab, setTab] = useState<S>("estimated");
  const [picked, setPicked] = useState<string[]>([]);
  const [act, setAct] = useState<"approve" | "pay" | "void" | null>(null);
  const q = useRows<Row[]>(["admin_pay", tab], () =>
    db()
      .from("compensation_entries")
      .select(
        "*, person:profiles!compensation_entries_instructor_id_fkey(id,full_name,headline), bookings(status)",
      )
      .eq("status", tab)
      .order("created_at")
      .limit(500),
  );
  const ready = (r: Row) =>
    r.kind !== "teaching" ||
    !["requested", "confirmed", "delivered", "disputed"].includes(r.bookings?.status ?? "");
  const go = (t: S) => {
    setTab(t);
    setPicked([]);
  };
  const total = (q.data ?? [])
    .filter((r) => picked.includes(r.id))
    .reduce((n, r) => n + r.amount_cents, 0);
  const save = (rs: Row[]) =>
    downloadFile(
      `instructor-pay-${tab}.csv`,
      "text/csv",
      csv(
        [
          "Instructor",
          "Type",
          "For",
          "Minutes",
          "Hourly rate",
          "Amount",
          "Status",
          "Reference",
          "Date",
        ],
        rs.map((r) => [
          r.person?.full_name ?? "",
          label(r.kind),
          r.note,
          r.minutes,
          r.rate_cents / 100,
          r.amount_cents / 100,
          r.status,
          r.payment_reference,
          date(r.created_at),
        ]),
      ),
    );
  return (
    <Page
      title="Instructor pay"
      intro="Approve finished work, pay people with your own payroll or bank, then record the payment here."
      action={
        <Button variant="outline" disabled={!q.data?.length} onClick={() => save(q.data!)}>
          Download CSV
        </Button>
      }
    >
      <Tabs
        value={tab}
        onChange={go}
        items={[
          ["estimated", "Estimated"],
          ["approved", "Approved"],
          ["paid", "Paid"],
          ["void", "Void"],
        ]}
      />
      {picked.length > 0 && (
        <div className="flex flex-wrap items-center justify-between gap-3 rounded-xl bg-accent p-4">
          <p className="font-medium">
            {plural(picked.length, "entry", "entries")}, {money(total)}
          </p>
          <div className="flex gap-2">
            {tab === "estimated" && <Button onClick={() => setAct("approve")}>Approve</Button>}
            {tab === "approved" && <Button onClick={() => setAct("pay")}>Record payment</Button>}
            <Button variant="outline" onClick={() => setAct("void")}>
              Void
            </Button>
          </div>
        </div>
      )}
      <Load q={q}>
        {(rs) =>
          rs.length === 0 ? (
            <Empty title={`No ${tab} pay`} />
          ) : (
            <Table
              caption={`${label(tab)} pay`}
              head={["Select", "Instructor", "For", "Type", "Minutes", "Rate", "Amount", "Status"]}
            >
              {rs.map((r) => (
                <tr key={r.id}>
                  <td>
                    {["estimated", "approved"].includes(tab) &&
                      (ready(r) ? (
                        <input
                          type="checkbox"
                          className="size-5 accent-primary"
                          aria-label={`Select ${r.person?.full_name}, ${money(r.amount_cents)}`}
                          checked={picked.includes(r.id)}
                          onChange={(e) =>
                            setPicked(
                              e.target.checked
                                ? [...picked, r.id]
                                : picked.filter((x) => x !== r.id),
                            )
                          }
                        />
                      ) : (
                        <span className="text-xs text-muted-foreground">Session open</span>
                      ))}
                  </td>
                  <td className="font-medium">{r.person?.full_name}</td>
                  <td>
                    {r.note}
                    {r.payment_reference && (
                      <span className="block text-muted-foreground">Ref {r.payment_reference}</span>
                    )}
                  </td>
                  <td>{label(r.kind)}</td>
                  <td>{r.minutes}</td>
                  <td>{money(r.rate_cents)}</td>
                  <td className="font-medium">{money(r.amount_cents)}</td>
                  <td>
                    <Status s={r.status} />
                  </td>
                </tr>
              ))}
            </Table>
          )
        }
      </Load>
      {act && (
        <FormModal
          title={
            {
              approve: "Approve this pay?",
              pay: "Record this payment",
              void: "Void these entries?",
            }[act]
          }
          note={`${plural(picked.length, "entry", "entries")}, ${money(total)}.${act === "pay" ? " This only records a payment you made elsewhere." : ""}`}
          button={{ approve: "Approve", pay: "Record payment", void: "Void" }[act]}
          danger={act === "void"}
          onClose={() => setAct(null)}
          run={async (f) => {
            await rpc("admin_update_pay", {
              p_ids: picked,
              p_action: act,
              p_reference: f.ref ?? null,
            });
            setPicked([]);
          }}
        >
          {act === "pay" && (
            <Field label="Payment reference">
              {(p) => <Input {...p} name="ref" required maxLength={120} />}
            </Field>
          )}
        </FormModal>
      )}
    </Page>
  );
}
