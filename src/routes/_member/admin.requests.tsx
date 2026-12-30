import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { db } from "@/integrations/supabase/client";
import { rpc, useAction, useRows, type Person } from "@/lib/api";
import { date, label } from "@/lib/format";
import { FormModal } from "@/components/forms";
import { Empty, Facts, Field, Load, Page, Panel, Select, Status, Tabs } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import type { CustomRequest } from "./app.requests";
type R = CustomRequest & {
  person: Person | null;
  instructor: Person | null;
  organizations: { name: string } | null;
};
export const Route = createFileRoute("/_member/admin/requests")({ component: Requests });
function Requests() {
  const [tab, setTab] = useState<"custom" | "ideas">("custom");
  const [open, setOpen] = useState<{ r: R; ok: boolean } | null>(null);
  const q = useRows<R[]>(["admin_requests"], () =>
    db()
      .from("custom_requests")
      .select(
        "*, person:profiles!custom_requests_user_id_fkey(id,full_name,headline), instructor:profiles!custom_requests_instructor_id_fkey(id,full_name,headline), organizations(name)",
      )
      .order("created_at", { ascending: false }),
  );
  const ideas = useRows<
    {
      id: string;
      title: string;
      reason: string;
      status: string;
      created_at: string;
      organizations: { name: string } | null;
    }[]
  >(["admin_ideas"], () =>
    db()
      .from("module_suggestions")
      .select("*, organizations(name)")
      .order("created_at", { ascending: false }),
  );
  const people = useRows<
    {
      user_id: string;
      person: { full_name: string; eic_profiles: { can_teach: string[] } | null } | null;
    }[]
  >(["approved_people"], () =>
    db()
      .from("instructor_applications")
      .select(
        "user_id, person:profiles!instructor_applications_user_id_fkey(full_name,eic_profiles(can_teach))",
      )
      .eq("status", "approved"),
  );
  const set = useAction(
    (a: { id: string; s: string }) => rpc("admin_update_suggestion", { p_id: a.id, p_status: a.s }),
    "Saved.",
  );
  return (
    <Page
      title="Requests"
      intro="Check that a request is about learning a skill, has no confidential details and doesn't ask for finished company work."
    >
      <Tabs
        value={tab}
        onChange={setTab}
        items={[
          ["custom", "Custom learning"],
          ["ideas", "Module ideas"],
        ]}
      />
      {tab === "custom" ? (
        <Load q={q}>
          {(rs) =>
            rs.length === 0 ? (
              <Empty title="No custom requests" />
            ) : (
              <ul className="space-y-4">
                {rs.map((r) => (
                  <li key={r.id}>
                    <Panel
                      title={r.skill}
                      note={`${r.person?.full_name}, ${r.organizations?.name}. ${date(r.created_at)}.`}
                      action={<Status s={r.status} />}
                    >
                      <Facts
                        items={[
                          ["Software", r.software],
                          ["Level", label(r.level)],
                          ["Process to improve", r.process],
                          ["Goal", r.outcome],
                          ["Matched with", r.instructor?.full_name],
                          ["Credits", r.credits],
                          ["Your note", r.review_note],
                        ]}
                      />
                      {["submitted", "approved"].includes(r.status) && (
                        <div className="mt-5 flex gap-2">
                          <Button onClick={() => setOpen({ r, ok: true })}>
                            {r.status === "approved" ? "Change match" : "Approve and match"}
                          </Button>
                          <Button variant="outline" onClick={() => setOpen({ r, ok: false })}>
                            Decline
                          </Button>
                        </div>
                      )}
                    </Panel>
                  </li>
                ))}
              </ul>
            )
          }
        </Load>
      ) : (
        <Load q={ideas}>
          {(xs) =>
            xs.length === 0 ? (
              <Empty title="No module ideas yet">Company administrators can suggest them.</Empty>
            ) : (
              <ul className="divide-y rounded-xl border bg-card">
                {xs.map((x) => (
                  <li key={x.id} className="flex flex-wrap items-center justify-between gap-4 p-5">
                    <div className="max-w-xl">
                      <p className="font-medium">{x.title}</p>
                      <p className="text-sm text-muted-foreground">
                        {x.organizations?.name}, {date(x.created_at)}
                      </p>
                      {x.reason && <p className="mt-1 text-sm">{x.reason}</p>}
                    </div>
                    <Select
                      aria-label={`Status of ${x.title}`}
                      className="w-36"
                      value={x.status}
                      onChange={(e) => set.mutate({ id: x.id, s: e.target.value })}
                    >
                      {["open", "planned", "delivered", "declined"].map((s) => (
                        <option key={s} value={s}>
                          {label(s)}
                        </option>
                      ))}
                    </Select>
                  </li>
                ))}
              </ul>
            )
          }
        </Load>
      )}
      {open && (
        <FormModal
          title={open.ok ? "Approve and match" : "Decline this request"}
          note={open.r.skill}
          button={open.ok ? "Approve" : "Decline"}
          danger={!open.ok}
          onClose={() => setOpen(null)}
          run={(f) =>
            rpc("admin_review_custom_request", {
              p_request: open.r.id,
              p_approve: open.ok,
              p_instructor: f.instructor ?? null,
              p_credits: f.credits ? Number(f.credits) : null,
              p_note: f.note,
            })
          }
        >
          {open.ok && (
            <>
              <Field label="Instructor">
                {(p) => (
                  <Select
                    {...p}
                    name="instructor"
                    required
                    defaultValue={open.r.instructor_id ?? ""}
                  >
                    <option value="" disabled>
                      Choose one
                    </option>
                    {(people.data ?? []).map((x) => (
                      <option key={x.user_id} value={x.user_id}>
                        {x.person?.full_name}
                        {x.person?.eic_profiles?.can_teach.length
                          ? ` (${x.person.eic_profiles.can_teach.join(", ")})`
                          : ""}
                      </option>
                    ))}
                  </Select>
                )}
              </Field>
              <Field label="Credits" hint="One credit is 30 minutes.">
                {(p) => (
                  <Input
                    {...p}
                    name="credits"
                    type="number"
                    min={1}
                    max={8}
                    defaultValue={open.r.credits ?? 2}
                    required
                  />
                )}
              </Field>
            </>
          )}
          <Field label="Note to the professional">
            {(p) => <Textarea {...p} name="note" rows={3} maxLength={1000} required={!open.ok} />}
          </Field>
        </FormModal>
      )}
    </Page>
  );
}
