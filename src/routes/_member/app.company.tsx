import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { toast } from "sonner";
import { db } from "@/integrations/supabase/client";
import { rpc, useAction, useMe, useRows, useRpc, type Me, type Org } from "@/lib/api";
import { date, label, list, money, plural } from "@/lib/format";
import { CreateCompany } from "@/components/onboarding";
import { FormModal, values } from "@/components/forms";
import { CompanyReport } from "@/components/report";
import {
  Busy,
  Empty,
  Field,
  Load,
  Page,
  Panel,
  Select,
  Stats,
  Status,
  Table,
  Tabs,
  Tags,
} from "@/components/kit";
import { INDUSTRIES } from "@/components/profile-form";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";

export const Route = createFileRoute("/_member/app/company")({ component: Company });
type Account = { available: number; reserved: number; redeemed: number; purchased: number };
const useAccount = (org: string) =>
  useRows<Account | null>(["account", org], () =>
    db().from("credit_accounts").select("*").eq("org_id", org).maybeSingle(),
  );
const inviteUrl = (t: string) => `${window.location.origin}/join/${t}`;
async function copyInvite(t: string) {
  try {
    await navigator.clipboard.writeText(inviteUrl(t));
    toast.success("Invitation link copied. Send it to them yourself.");
  } catch {
    toast.error("We couldn't copy the link. Select it and copy it instead.");
  }
}

function Company() {
  const { data: me } = useMe();
  const [tab, setTab] = useState<"overview" | "people" | "credits" | "reports">("overview");
  const org = me!.org;
  if (me!.kind === "eic")
    return (
      <Page title="Company">
        <Empty title="Company workspaces are for professionals" />
      </Page>
    );
  if (!org)
    return (
      <Page title="Company" intro="Sessions are paid for with company credits.">
        <Panel title="Joining a colleague's workspace?">
          <p className="text-muted-foreground">
            Ask your company administrator for an invitation link and open it while signed in.
          </p>
        </Panel>
        <Panel
          title="Set up a workspace for your company"
          note="You become its administrator. LaunchPad reviews new companies before they can buy credits."
        >
          <CreateCompany />
        </Panel>
      </Page>
    );
  if (org.role !== "admin")
    return (
      <Page title={org.name} action={<Status s={org.status} />}>
        <Panel title="Approved software" note="Choose from this list when you book.">
          {org.approved_software.length ? (
            <Tags items={org.approved_software} />
          ) : (
            <p className="text-muted-foreground">Your administrator hasn't listed any yet.</p>
          )}
        </Panel>
      </Page>
    );
  return (
    <Page
      title={org.name}
      intro="Manage people, credits and results."
      action={<Status s={org.status} />}
    >
      {org.status === "pending" && (
        <div className="rounded-xl bg-accent p-5">
          <p className="font-semibold">Waiting for LaunchPad to approve your workspace</p>
          <p className="text-sm text-muted-foreground">
            You can invite people now. Buying credits and booking open after approval.
          </p>
        </div>
      )}
      <Tabs
        value={tab}
        onChange={setTab}
        items={[
          ["overview", "Overview"],
          ["people", "People"],
          ["credits", "Credits"],
          ["reports", "Reports"],
        ]}
      />
      {tab === "overview" && <Overview org={org} />}
      {tab === "people" && <People org={org} me={me!} />}
      {tab === "credits" && <Credits org={org} />}
      {tab === "reports" && <CompanyReport org={org.id} name={org.name} />}
    </Page>
  );
}
function Balance({ org }: { org: string }) {
  const q = useAccount(org);
  return (
    <Load q={q}>
      {(a) => (
        <Stats
          items={[
            {
              label: "Available credits",
              value: a?.available ?? 0,
              note: "One credit is 30 minutes",
            },
            { label: "Held for sessions", value: a?.reserved ?? 0 },
            { label: "Used", value: a?.redeemed ?? 0 },
            { label: "Purchased", value: a?.purchased ?? 0 },
          ]}
        />
      )}
    </Load>
  );
}
function Overview({ org }: { org: Org }) {
  const [suggest, setSuggest] = useState(false);
  const ideas = useRows<{ id: string; title: string; status: string; created_at: string }[]>(
    ["suggestions", org.id],
    () =>
      db()
        .from("module_suggestions")
        .select("*")
        .eq("org_id", org.id)
        .order("created_at", { ascending: false }),
  );
  const full = useRows<{ industry: string } | null>(["org", org.id], () =>
    db().from("organizations").select("industry").eq("id", org.id).maybeSingle(),
  );
  const save = useAction(
    (f: Record<string, string>) =>
      rpc("update_organization", {
        p_org: org.id,
        p_name: f.name,
        p_industry: f.industry,
        p_software: list(f.software),
      }),
    "Saved.",
  );
  return (
    <>
      <Balance org={org.id} />
      <Panel title="Company details">
        <Load q={full}>
          {(o) => (
            <form className="grid gap-5 sm:grid-cols-2" onSubmit={(e) => save.mutate(values(e))}>
              <Field label="Company name">
                {(p) => (
                  <Input
                    {...p}
                    name="name"
                    defaultValue={org.name}
                    required
                    minLength={2}
                    maxLength={160}
                  />
                )}
              </Field>
              <Field label="Industry">
                {(p) => (
                  <Select {...p} name="industry" defaultValue={o?.industry}>
                    <option value="">Choose one</option>
                    {INDUSTRIES.map((i) => (
                      <option key={i}>{i}</option>
                    ))}
                  </Select>
                )}
              </Field>
              <Field
                className="sm:col-span-2"
                label="Approved software"
                hint="Separate with commas. Employees choose from this list when they book."
              >
                {(p) => (
                  <Input
                    {...p}
                    name="software"
                    defaultValue={org.approved_software.join(", ")}
                    maxLength={500}
                  />
                )}
              </Field>
              <div>
                <Busy type="submit" busy={save.isPending}>
                  Save details
                </Busy>
              </div>
            </form>
          )}
        </Load>
      </Panel>
      <Panel
        title="Modules you would like next"
        action={
          <Button size="sm" variant="outline" onClick={() => setSuggest(true)}>
            Suggest a module
          </Button>
        }
      >
        <Load q={ideas}>
          {(xs) =>
            xs.length ? (
              <ul className="space-y-2">
                {xs.map((x) => (
                  <li key={x.id} className="flex items-center justify-between gap-4">
                    <span>{x.title}</span>
                    <Status s={x.status} />
                  </li>
                ))}
              </ul>
            ) : (
              <p className="text-muted-foreground">
                Tell us which digital skill would help your team most.
              </p>
            )
          }
        </Load>
      </Panel>
      {suggest && (
        <FormModal
          title="Suggest a module"
          button="Send"
          done="Thank you. LaunchPad will review it."
          onClose={() => setSuggest(false)}
          run={(f) =>
            rpc("suggest_module", { p_org: org.id, p_title: f.title, p_reason: f.reason })
          }
        >
          <Field label="Skill or topic">
            {(p) => <Input {...p} name="title" required minLength={3} maxLength={160} />}
          </Field>
          <Field label="Why would it help? (optional)">
            {(p) => <Textarea {...p} name="reason" rows={3} maxLength={1500} />}
          </Field>
        </FormModal>
      )}
    </>
  );
}
type Member = {
  member_id: string;
  user_id: string;
  full_name: string;
  role: string;
  active: boolean;
  credit_limit: number | null;
  completed: number;
  upcoming: number;
  credits_used: number;
  credits_held: number;
};
type Invite = {
  id: string;
  email: string;
  role: string;
  token: string;
  expires_at: string;
  accepted_at: string | null;
  revoked_at: string | null;
};
function People({ org, me }: { org: Org; me: Me }) {
  const [adding, setAdding] = useState(false);
  const [edit, setEdit] = useState<Member | null>(null);
  const people = useRpc<Member[]>("org_people", { p_org: org.id });
  const invites = useRows<Invite[]>(["invites", org.id], () =>
    db()
      .from("organization_invites")
      .select("*")
      .eq("org_id", org.id)
      .is("accepted_at", null)
      .is("revoked_at", null)
      .order("created_at", { ascending: false }),
  );
  const revoke = useAction(
    (id: string) => rpc("revoke_invite", { p_invite: id }),
    "Invitation withdrawn.",
  );
  return (
    <>
      <div className="flex flex-wrap items-center justify-between gap-4">
        <p className="max-w-xl text-sm text-muted-foreground">
          You see how many credits each person uses. You don't see their test scores, reviews or
          learning goals.
        </p>
        <Button onClick={() => setAdding(true)}>Invite someone</Button>
      </div>
      <Load q={people}>
        {(ps) => (
          <Table
            caption="People"
            head={["Name", "Role", "Completed", "Upcoming", "Credits used", "Held", "Limit", ""]}
          >
            {ps.map((p) => (
              <tr key={p.member_id}>
                <td className="font-medium">
                  {p.full_name || "Setting up profile"}
                  {!p.active && (
                    <span className="ml-2">
                      <Status s="none">Removed</Status>
                    </span>
                  )}
                </td>
                <td>{label(p.role)}</td>
                <td>{p.completed}</td>
                <td>{p.upcoming}</td>
                <td>{p.credits_used}</td>
                <td>{p.credits_held}</td>
                <td>{p.credit_limit ?? "None"}</td>
                <td className="text-right">
                  <Button size="sm" variant="outline" onClick={() => setEdit(p)}>
                    Edit<span className="sr-only"> {p.full_name}</span>
                  </Button>
                </td>
              </tr>
            ))}
          </Table>
        )}
      </Load>
      <Panel
        title="Open invitations"
        note="LaunchPad doesn't send emails for you yet. Copy each link and send it yourself. Links last 14 days and only work for that email address."
      >
        <Load q={invites}>
          {(xs) =>
            xs.length ? (
              <ul className="divide-y">
                {xs.map((i) => (
                  <li key={i.id} className="flex flex-wrap items-center justify-between gap-3 py-3">
                    <div>
                      <p className="font-medium">{i.email}</p>
                      <p className="text-sm text-muted-foreground">
                        {label(i.role)},{" "}
                        {Date.parse(i.expires_at) < Date.now()
                          ? "expired"
                          : `until ${date(i.expires_at)}`}
                      </p>
                    </div>
                    <div className="flex gap-2">
                      <Button size="sm" variant="outline" onClick={() => copyInvite(i.token)}>
                        Copy link<span className="sr-only"> for {i.email}</span>
                      </Button>
                      <Button size="sm" variant="ghost" onClick={() => revoke.mutate(i.id)}>
                        Withdraw<span className="sr-only"> {i.email}</span>
                      </Button>
                    </div>
                  </li>
                ))}
              </ul>
            ) : (
              <p className="text-muted-foreground">No open invitations.</p>
            )
          }
        </Load>
      </Panel>
      {adding && (
        <FormModal
          title="Invite someone"
          note="We create a link for you to send."
          button="Create and copy link"
          done="Invitation created."
          onClose={() => setAdding(false)}
          run={async (f) => {
            const t = await rpc<string>("invite_member", {
              p_org: org.id,
              p_email: f.email,
              p_role: f.role,
            });
            await copyInvite(t);
          }}
        >
          <Field label="Work email">
            {(p) => <Input {...p} name="email" type="email" required maxLength={254} />}
          </Field>
          <Field label="Role">
            {(p) => (
              <Select {...p} name="role">
                <option value="employee">Employee: books and learns</option>
                <option value="admin">Administrator: also manages people and credits</option>
              </Select>
            )}
          </Field>
        </FormModal>
      )}
      {edit && (
        <FormModal
          title={edit.full_name || "Member"}
          button="Save changes"
          onClose={() => setEdit(null)}
          run={(f) =>
            rpc("update_member", {
              p_member: edit.member_id,
              p_role: f.role ?? edit.role,
              p_active: f.active ? f.active === "yes" : edit.active,
              p_limit: f.limit === "" ? null : Number(f.limit),
            })
          }
        >
          {edit.user_id !== me.id && (
            <>
              <Field label="Role">
                {(p) => (
                  <Select {...p} name="role" defaultValue={edit.role}>
                    <option value="employee">Employee</option>
                    <option value="admin">Administrator</option>
                  </Select>
                )}
              </Field>
              <Field
                label="Access"
                hint="Removing someone keeps their past sessions in your totals."
              >
                {(p) => (
                  <Select {...p} name="active" defaultValue={edit.active ? "yes" : "no"}>
                    <option value="yes">Active</option>
                    <option value="no">Removed</option>
                  </Select>
                )}
              </Field>
            </>
          )}
          <Field
            label="Credit limit"
            hint="The most credits this person can use in total. Leave empty for no limit."
          >
            {(p) => (
              <Input
                {...p}
                name="limit"
                type="number"
                min={0}
                defaultValue={edit.credit_limit ?? ""}
              />
            )}
          </Field>
        </FormModal>
      )}
    </>
  );
}
export type Purchase = {
  id: string;
  org_id: string;
  package_name: string;
  credits: number;
  amount_cents: number;
  status: string;
  invoice_number: string | null;
  allocated_at: string | null;
  paid_at: string | null;
  created_at: string;
  organizations?: { name: string } | null;
};
function Credits({ org }: { org: Org }) {
  const [pick, setPick] = useState<{
    id: string;
    name: string;
    credits: number;
    price_cents: number;
  } | null>(null);
  const packs = useRows<{ id: string; name: string; credits: number; price_cents: number }[]>(
    ["packages"],
    () => db().from("credit_packages").select("*").eq("active", true).order("sort"),
  );
  const buys = useRows<Purchase[]>(["purchases", org.id], () =>
    db()
      .from("credit_purchases")
      .select("*")
      .eq("org_id", org.id)
      .order("created_at", { ascending: false }),
  );
  const ledger = useRows<
    { id: number; kind: string; amount: number; note: string; created_at: string }[]
  >(["ledger", org.id], () =>
    db()
      .from("credit_ledger")
      .select("id,kind,amount,note,created_at")
      .eq("org_id", org.id)
      .order("id", { ascending: false })
      .limit(100),
  );
  const sign: Record<string, string> = {
    purchase: "+",
    refund: "+",
    release: "+",
    reserve: "−",
    redeem: "",
  };
  const says: Record<string, string> = {
    purchase: "Credits added",
    adjustment: "Adjusted by LaunchPad",
    reserve: "Held for a session",
    release: "Returned to your balance",
    redeem: "Used from held credits",
    refund: "Refunded",
  };
  return (
    <>
      <Balance org={org.id} />
      <section>
        <h2 className="mb-3 text-lg font-semibold">Request credits</h2>
        <Load q={packs}>
          {(ps) => (
            <ul className="grid gap-4 md:grid-cols-3">
              {ps.map((p) => (
                <li key={p.id} className="rounded-xl border bg-card p-5">
                  <h3 className="font-semibold">{p.name}</h3>
                  <p className="tnum mt-1 text-2xl font-semibold">{money(p.price_cents, true)}</p>
                  <p className="mb-4 text-sm text-muted-foreground">
                    {p.credits} credits, {p.credits / 2} hours of live instruction
                  </p>
                  <Button
                    variant="outline"
                    disabled={org.status !== "approved"}
                    onClick={() => setPick(p)}
                  >
                    Request<span className="sr-only"> {p.name}</span>
                  </Button>
                </li>
              ))}
            </ul>
          )}
        </Load>
        <p className="mt-3 text-sm text-muted-foreground">
          You pay by invoice. LaunchPad adds the credits after confirming your order.
        </p>
      </section>
      <section>
        <h2 className="mb-3 text-lg font-semibold">Orders</h2>
        <Load q={buys}>
          {(xs) =>
            xs.length ? (
              <Table
                caption="Orders"
                head={[
                  "Date",
                  "Package",
                  "Credits",
                  "Amount",
                  "Invoice",
                  "Credits added",
                  "Status",
                ]}
              >
                {xs.map((x) => (
                  <tr key={x.id}>
                    <td>{date(x.created_at)}</td>
                    <td>{x.package_name}</td>
                    <td>{x.credits}</td>
                    <td>{money(x.amount_cents)}</td>
                    <td>{x.invoice_number ?? "Not issued"}</td>
                    <td>{x.allocated_at ? date(x.allocated_at) : "Not yet"}</td>
                    <td>
                      <Status s={x.status} />
                    </td>
                  </tr>
                ))}
              </Table>
            ) : (
              <Empty title="No orders yet" />
            )
          }
        </Load>
      </section>
      <section>
        <h2 className="mb-3 text-lg font-semibold">Credit history</h2>
        <Load q={ledger}>
          {(xs) =>
            xs.length ? (
              <Table caption="Credit history" head={["Date", "What happened", "Credits", "Note"]}>
                {xs.map((x) => (
                  <tr key={x.id}>
                    <td>{date(x.created_at)}</td>
                    <td>{says[x.kind]}</td>
                    <td>
                      {x.kind === "adjustment"
                        ? x.amount > 0
                          ? `+${x.amount}`
                          : `−${-x.amount}`
                        : `${sign[x.kind]}${x.amount}`}
                    </td>
                    <td className="text-muted-foreground">{x.note}</td>
                  </tr>
                ))}
              </Table>
            ) : (
              <Empty title="No credit activity yet" />
            )
          }
        </Load>
      </section>
      {pick && (
        <FormModal
          title={`Request ${pick.name}?`}
          note={`${plural(pick.credits, "credit")} for ${money(pick.price_cents, true)}. LaunchPad will send an invoice. You aren't charged now.`}
          button="Send request"
          done="Request sent. LaunchPad will be in touch with an invoice."
          onClose={() => setPick(null)}
          run={() => rpc("request_purchase", { p_org: org.id, p_package: pick.id })}
        />
      )}
    </>
  );
}
