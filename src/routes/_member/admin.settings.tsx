import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { db } from "@/integrations/supabase/client";
import { rpc, useAction, useRows } from "@/lib/api";
import { date, money } from "@/lib/format";
import { FormModal, values } from "@/components/forms";
import { Busy, Empty, Field, Load, Page, Panel, Select, Status, Table } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
type Pack = {
  id: string;
  name: string;
  price_cents: number;
  credits: number;
  active: boolean;
  sort: number;
};
type Expense = {
  id: string;
  incurred_on: string;
  category: string;
  amount_cents: number;
  note: string;
};
type Line = [key: string, text: string, hint: string, min: number, max: number];
const GROUPS: [string, string, Line[]][] = [
  [
    "Money",
    "New rates apply to sessions and preparation logged from now on.",
    [
      ["instructor_rate_cents", "Session pay per hour ($)", "", 0, 1000],
      ["preparation_rate_cents", "Preparation pay per hour ($)", "", 0, 1000],
      [
        "admin_cost_per_session_cents",
        "Assumed admin cost per session ($)",
        "Only used in your contribution estimate.",
        0,
        1000,
      ],
    ],
  ],
  [
    "Booking and cancellation",
    "Professionals see these before they book.",
    [
      ["cancel_free_hours", "Free cancellation until (hours before)", "", 0, 336],
      ["late_cancel_charge_pct", "Credits used after a late cancellation (%)", "", 0, 100],
      ["no_show_charge_pct", "Credits used when the professional is absent (%)", "", 0, 100],
      ["min_notice_hours", "Shortest notice for a booking (hours)", "", 0, 336],
      ["max_advance_days", "Furthest ahead someone can book (days)", "", 1, 365],
      ["auto_complete_hours", "Close a session without a review after (hours)", "", 1, 720],
    ],
  ],
  [
    "Data retention",
    "Applied when you run the clean-up below. Financial records are never removed.",
    [
      ["retain_notifications_days", "Keep notifications (days)", "", 30, 3650],
      ["retain_leads_days", "Keep closed inquiries (days)", "", 30, 3650],
      ["retain_free_text_days", "Keep problems, solution notes and messages (days)", "", 30, 3650],
    ],
  ],
];
export const Route = createFileRoute("/_member/admin/settings")({ component: SettingsPage });
function SettingsPage() {
  const q = useRows<Record<string, number>>(["admin_settings"], () =>
    db().from("platform_settings").select("*").single(),
  );
  const packs = useRows<Pack[]>(["admin_packages"], () =>
    db().from("credit_packages").select("*").order("sort"),
  );
  const costs = useRows<Expense[]>(["admin_expenses"], () =>
    db()
      .from("delivery_expenses")
      .select("*")
      .order("incurred_on", { ascending: false })
      .limit(200),
  );
  const [pack, setPack] = useState<Pack | "new" | null>(null);
  const [adding, setAdding] = useState(false);
  const save = useAction(
    (f: Record<string, string>) =>
      rpc("admin_save_settings", {
        p: Object.fromEntries(
          Object.entries(f).map(([k, v]) => [
            k,
            k.endsWith("_cents") ? Math.round(Number(v) * 100) : Number(v),
          ]),
        ),
      }),
    "Settings saved.",
  );
  const clean = useAction(
    () => rpc<Record<string, number>>("admin_run_retention"),
    (r) =>
      `Removed ${Object.values(r as Record<string, number>).reduce((a, b) => a + b, 0)} old items.`,
  );
  const drop = useAction((id: string) => rpc("admin_remove_expense", { p_id: id }), "Removed.");
  const p = pack === "new" ? null : pack;
  return (
    <Page title="Settings">
      <Load q={q}>
        {(s) => (
          <>
            {GROUPS.map(([title, note, fields]) => (
              <Panel key={title} title={title} note={note}>
                <form onSubmit={(e) => save.mutate(values(e))}>
                  <div className="grid gap-5 sm:grid-cols-2 lg:grid-cols-3">
                    {fields.map(([k, text, hint, min, max]) => (
                      <Field key={k} label={text} hint={hint}>
                        {(x) => (
                          <Input
                            {...x}
                            name={k}
                            type="number"
                            required
                            min={min}
                            max={max}
                            step={k.endsWith("_cents") ? "0.01" : 1}
                            defaultValue={k.endsWith("_cents") ? s[k] / 100 : s[k]}
                          />
                        )}
                      </Field>
                    ))}
                  </div>
                  <div className="mt-5 flex flex-wrap gap-2">
                    <Busy type="submit" busy={save.isPending}>
                      Save
                    </Busy>
                    {title === "Data retention" && (
                      <Busy
                        type="button"
                        variant="outline"
                        busy={clean.isPending}
                        onClick={() => clean.mutate()}
                      >
                        Run clean-up now
                      </Busy>
                    )}
                  </div>
                </form>
              </Panel>
            ))}
          </>
        )}
      </Load>
      <section>
        <div className="mb-3 flex items-center justify-between">
          <h2 className="text-lg font-semibold">Credit packages</h2>
          <Button size="sm" variant="outline" onClick={() => setPack("new")}>
            Add a package
          </Button>
        </div>
        <Load q={packs}>
          {(xs) => (
            <Table
              caption="Credit packages"
              head={["Name", "Price", "Credits", "Per credit", "Status", ""]}
            >
              {xs.map((x) => (
                <tr key={x.id}>
                  <td className="font-medium">{x.name}</td>
                  <td>{money(x.price_cents)}</td>
                  <td>{x.credits}</td>
                  <td>{money(x.price_cents / x.credits)}</td>
                  <td>
                    <Status s={x.active ? "active" : "none"}>
                      {x.active ? "On sale" : "Hidden"}
                    </Status>
                  </td>
                  <td className="text-right">
                    <Button size="sm" variant="outline" onClick={() => setPack(x)}>
                      Edit<span className="sr-only"> {x.name}</span>
                    </Button>
                  </td>
                </tr>
              ))}
            </Table>
          )}
        </Load>
      </section>
      <section>
        <div className="mb-3 flex items-center justify-between">
          <h2 className="text-lg font-semibold">Direct delivery expenses</h2>
          <Button size="sm" variant="outline" onClick={() => setAdding(true)}>
            Add an expense
          </Button>
        </div>
        <Load q={costs}>
          {(xs) =>
            xs.length === 0 ? (
              <Empty title="No expenses recorded">
                Add software or other costs so your contribution estimate is right.
              </Empty>
            ) : (
              <Table caption="Expenses" head={["Date", "Category", "Amount", "Note", ""]}>
                {xs.map((x) => (
                  <tr key={x.id}>
                    <td>{date(x.incurred_on + "T12:00")}</td>
                    <td>{x.category}</td>
                    <td>{money(x.amount_cents)}</td>
                    <td>{x.note}</td>
                    <td className="text-right">
                      <Button size="sm" variant="ghost" onClick={() => drop.mutate(x.id)}>
                        Remove<span className="sr-only"> {x.category}</span>
                      </Button>
                    </td>
                  </tr>
                ))}
              </Table>
            )
          }
        </Load>
      </section>
      {pack && (
        <FormModal
          title={p ? "Edit package" : "Add a package"}
          note="Existing orders keep the price they were made at."
          button="Save package"
          onClose={() => setPack(null)}
          run={(f) =>
            rpc("admin_save_package", {
              p_id: p?.id ?? null,
              p_name: f.name,
              p_price_cents: Math.round(Number(f.price) * 100),
              p_credits: Number(f.credits),
              p_active: f.active === "yes",
              p_sort: p?.sort ?? 10,
            })
          }
        >
          <Field label="Name">
            {(x) => <Input {...x} name="name" required maxLength={80} defaultValue={p?.name} />}
          </Field>
          <div className="grid grid-cols-2 gap-4">
            <Field label="Price ($)">
              {(x) => (
                <Input
                  {...x}
                  name="price"
                  type="number"
                  min={0}
                  step="0.01"
                  required
                  defaultValue={p ? p.price_cents / 100 : ""}
                />
              )}
            </Field>
            <Field label="Credits">
              {(x) => (
                <Input
                  {...x}
                  name="credits"
                  type="number"
                  min={1}
                  required
                  defaultValue={p?.credits}
                />
              )}
            </Field>
          </div>
          <Field label="Availability">
            {(x) => (
              <Select {...x} name="active" defaultValue={p?.active === false ? "no" : "yes"}>
                <option value="yes">On sale</option>
                <option value="no">Hidden</option>
              </Select>
            )}
          </Field>
        </FormModal>
      )}
      {adding && (
        <FormModal
          title="Add an expense"
          button="Add expense"
          onClose={() => setAdding(false)}
          run={(f) =>
            rpc("admin_add_expense", {
              p_date: f.date,
              p_category: f.category,
              p_amount_cents: Math.round(Number(f.amount) * 100),
              p_note: f.note,
            })
          }
        >
          <div className="grid grid-cols-2 gap-4">
            <Field label="Date">{(x) => <Input {...x} name="date" type="date" required />}</Field>
            <Field label="Amount ($)">
              {(x) => <Input {...x} name="amount" type="number" min={0.01} step="0.01" required />}
            </Field>
          </div>
          <Field label="Category">
            {(x) => (
              <Input
                {...x}
                name="category"
                required
                minLength={2}
                maxLength={80}
                placeholder="Video meetings"
              />
            )}
          </Field>
          <Field label="Note">{(x) => <Input {...x} name="note" maxLength={500} />}</Field>
        </FormModal>
      )}
    </Page>
  );
}
