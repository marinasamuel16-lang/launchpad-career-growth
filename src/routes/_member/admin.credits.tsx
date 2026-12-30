import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { db } from "@/integrations/supabase/client";
import { rpc, useAction, useRows, useRpc } from "@/lib/api";
import { date, money } from "@/lib/format";
import { FormModal } from "@/components/forms";
import { Busy, Empty, Field, Load, Page, Select, Status, Table } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import type { Company } from "./admin.companies";
import type { Purchase } from "./app.company";
export const Route = createFileRoute("/_member/admin/credits")({ component: Credits });
function Credits() {
  const q = useRows<Purchase[]>(["admin_purchases"], () =>
    db()
      .from("credit_purchases")
      .select("*, organizations(name)")
      .order("created_at", { ascending: false })
      .limit(300),
  );
  const cs = useRpc<Company[]>("admin_companies");
  const [open, setOpen] = useState<
    { kind: "record" | "adjust" } | { kind: "invoice" | "cancel"; p: Purchase } | null
  >(null);
  const [key, setKey] = useState("");
  const act = useAction(
    (a: { id: string; action: string }) =>
      rpc("admin_update_purchase", { p_purchase: a.id, p_action: a.action, p_invoice: null }),
    "Saved.",
  );
  const show = (k: "record" | "adjust") => {
    setKey(crypto.randomUUID());
    setOpen({ kind: k });
  };
  const company = (
    <Field label="Company">
      {(p) => (
        <Select {...p} name="org" required defaultValue="">
          <option value="" disabled>
            Choose one
          </option>
          {(cs.data ?? [])
            .filter((c) => c.status === "approved")
            .map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
        </Select>
      )}
    </Field>
  );
  return (
    <Page
      title="Credits and invoices"
      intro="Send invoices with your own tool, then record them here. Adding credits and marking an invoice paid are separate steps."
      action={
        <>
          <Button variant="outline" onClick={() => show("adjust")}>
            Adjust a balance
          </Button>
          <Button onClick={() => show("record")}>Record an order</Button>
        </>
      }
    >
      <Load q={q}>
        {(ps) =>
          ps.length === 0 ? (
            <Empty title="No orders yet">Requests from companies appear here.</Empty>
          ) : (
            <Table
              caption="Orders"
              head={[
                "Date",
                "Company",
                "Package",
                "Credits",
                "Amount",
                "Invoice",
                "Status",
                "Credits added",
                "",
              ]}
            >
              {ps.map((p) => (
                <tr key={p.id}>
                  <td className="whitespace-nowrap">{date(p.created_at)}</td>
                  <td className="font-medium">{p.organizations?.name}</td>
                  <td>{p.package_name}</td>
                  <td>{p.credits}</td>
                  <td>{money(p.amount_cents)}</td>
                  <td>{p.invoice_number ?? "None"}</td>
                  <td>
                    <Status s={p.status} />
                  </td>
                  <td className="whitespace-nowrap">
                    {p.allocated_at ? date(p.allocated_at) : "No"}
                  </td>
                  <td>
                    <div className="flex justify-end gap-2">
                      {p.status === "requested" && (
                        <Button
                          size="sm"
                          variant="outline"
                          onClick={() => setOpen({ kind: "invoice", p })}
                        >
                          Invoice
                        </Button>
                      )}
                      {["invoiced", "paid"].includes(p.status) && !p.allocated_at && (
                        <Busy
                          size="sm"
                          busy={act.isPending}
                          onClick={() => act.mutate({ id: p.id, action: "allocate" })}
                        >
                          Add credits
                        </Busy>
                      )}
                      {p.status === "invoiced" && (
                        <Busy
                          size="sm"
                          variant="outline"
                          busy={act.isPending}
                          onClick={() => act.mutate({ id: p.id, action: "paid" })}
                        >
                          Mark paid
                        </Busy>
                      )}
                      {["requested", "invoiced"].includes(p.status) && !p.allocated_at && (
                        <Button
                          size="sm"
                          variant="ghost"
                          onClick={() => setOpen({ kind: "cancel", p })}
                        >
                          Cancel
                        </Button>
                      )}
                    </div>
                  </td>
                </tr>
              ))}
            </Table>
          )
        }
      </Load>
      {open?.kind === "record" && (
        <FormModal
          title="Record an order"
          note="For an order agreed outside the platform. It starts as invoiced; add the credits when you're ready."
          button="Record order"
          onClose={() => setOpen(null)}
          run={(f) =>
            rpc("admin_record_purchase", {
              p_org: f.org,
              p_name: f.name,
              p_credits: Number(f.credits),
              p_amount_cents: Math.round(Number(f.amount) * 100),
              p_invoice: f.invoice,
            })
          }
        >
          {company}
          <Field label="Package or description">
            {(p) => <Input {...p} name="name" required maxLength={120} />}
          </Field>
          <div className="grid grid-cols-2 gap-4">
            <Field label="Credits">
              {(p) => <Input {...p} name="credits" type="number" min={1} required />}
            </Field>
            <Field label="Amount in US dollars">
              {(p) => <Input {...p} name="amount" type="number" min={0} step="0.01" required />}
            </Field>
          </div>
          <Field label="Invoice number">
            {(p) => <Input {...p} name="invoice" required maxLength={60} />}
          </Field>
        </FormModal>
      )}
      {open?.kind === "adjust" && (
        <FormModal
          title="Adjust a balance"
          note="Use a negative number to remove credits. The change and your note stay in the company's credit history."
          button="Adjust"
          onClose={() => setOpen(null)}
          run={(f) =>
            rpc("admin_adjust_credits", {
              p_org: f.org,
              p_amount: Number(f.amount),
              p_note: f.note,
              p_key: key,
            })
          }
        >
          {company}
          <Field label="Credits to add or remove">
            {(p) => <Input {...p} name="amount" type="number" required />}
          </Field>
          <Field label="Reason">
            {(p) => <Input {...p} name="note" required minLength={5} maxLength={300} />}
          </Field>
        </FormModal>
      )}
      {open?.kind === "invoice" && (
        <FormModal
          title="Mark as invoiced"
          note={`${open.p.organizations?.name}, ${open.p.package_name}, ${money(open.p.amount_cents)}`}
          button="Save invoice"
          onClose={() => setOpen(null)}
          run={(f) =>
            rpc("admin_update_purchase", {
              p_purchase: open.p.id,
              p_action: "invoice",
              p_invoice: f.invoice,
            })
          }
        >
          <Field label="Invoice number">
            {(p) => <Input {...p} name="invoice" required maxLength={60} />}
          </Field>
        </FormModal>
      )}
      {open?.kind === "cancel" && (
        <FormModal
          title="Cancel this order?"
          note={`${open.p.organizations?.name}, ${open.p.package_name}`}
          button="Cancel order"
          danger
          onClose={() => setOpen(null)}
          run={() =>
            rpc("admin_update_purchase", {
              p_purchase: open.p.id,
              p_action: "cancel",
              p_invoice: null,
            })
          }
        />
      )}
    </Page>
  );
}
