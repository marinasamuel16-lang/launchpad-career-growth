import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { db } from "@/integrations/supabase/client";
import { rpc, useModules, useRows, type Person } from "@/lib/api";
import { date } from "@/lib/format";
import { FormModal } from "@/components/forms";
import { Empty, Field, Load, Page, Panel, Select, Status, Table, Tabs } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/textarea";
// The eight criteria in both modules' teaching-quality rubric, each scored 1 to 4.
const RUBRIC = [
  "Data protection",
  "Accuracy",
  "Clear explanation",
  "Demonstration",
  "Coaching",
  "Active practice",
  "Critical review",
  "Time and close",
];
// The two written exercises in each module's qualification assessment. Marked by hand with the administrator key.
const EXERCISES = [
  ["Finding mistakes", "Exercise: finding mistakes"],
  ["Practical test", "Exercise: practical test, 18 of 20"],
] as const;
type App = {
  id: string;
  user_id: string;
  motivation: string;
  experience: string;
  module_ids: string[];
  status: string;
  review_note: string;
  created_at: string;
  person:
    | (Person & {
        eic_profiles: { university: string; major: string; graduation_year: number | null } | null;
      })
    | null;
};
type Qual = {
  id: string;
  status: string;
  test_score: number | null;
  rubric_score: number | null;
  updated_at: string;
  person: Person | null;
  modules: { title: string } | null;
};
export const Route = createFileRoute("/_member/admin/instructors")({ component: Instructors });
function Instructors() {
  const [tab, setTab] = useState<"apps" | "quals">("apps");
  const [open, setOpen] = useState<
    { kind: "approve" | "reject"; a: App } | { kind: "score" | "revoke"; q: Qual } | null
  >(null);
  const mods = useModules();
  const apps = useRows<App[]>(["admin_apps"], () =>
    db()
      .from("instructor_applications")
      .select(
        "*, person:profiles!instructor_applications_user_id_fkey(id,full_name,headline,eic_profiles(university,major,graduation_year))",
      )
      .order("created_at", { ascending: false }),
  );
  const quals = useRows<Qual[]>(["admin_quals"], () =>
    db()
      .from("instructor_qualifications")
      .select(
        "*, person:profiles!instructor_qualifications_user_id_fkey(id,full_name,headline), modules(title)",
      )
      .order("updated_at", { ascending: false }),
  );
  return (
    <Page
      title="Instructors"
      intro="Approve applicants, then score a practice lesson before they can teach a module."
    >
      <Tabs
        value={tab}
        onChange={setTab}
        items={[
          ["apps", "Applications"],
          ["quals", "Qualifications"],
        ]}
      />
      {tab === "apps" ? (
        <Load q={apps}>
          {(as) =>
            as.length === 0 ? (
              <Empty title="No applications yet" />
            ) : (
              <ul className="space-y-4">
                {as.map((a) => {
                  const e = a.person?.eic_profiles;
                  return (
                    <li key={a.id}>
                      <Panel
                        title={a.person?.full_name}
                        note={
                          [e?.major, e?.university, e?.graduation_year].filter(Boolean).join(", ") +
                          ` · Applied ${date(a.created_at)}`
                        }
                        action={<Status s={a.status} />}
                      >
                        <dl className="space-y-4 text-sm">
                          <div>
                            <dt className="text-muted-foreground">Wants to teach</dt>
                            <dd>
                              {(mods.data ?? [])
                                .filter((m) => a.module_ids.includes(m.id))
                                .map((m) => m.title)
                                .join(", ") || "Not specified"}
                            </dd>
                          </div>
                          <div>
                            <dt className="text-muted-foreground">Why</dt>
                            <dd className="whitespace-pre-wrap">{a.motivation}</dd>
                          </div>
                          <div>
                            <dt className="text-muted-foreground">Experience</dt>
                            <dd className="whitespace-pre-wrap">{a.experience}</dd>
                          </div>
                        </dl>
                        <div className="mt-5 flex gap-2">
                          {a.status !== "approved" && (
                            <Button onClick={() => setOpen({ kind: "approve", a })}>Approve</Button>
                          )}
                          {a.status !== "rejected" && (
                            <Button
                              variant="outline"
                              onClick={() => setOpen({ kind: "reject", a })}
                            >
                              {a.status === "approved" ? "Withdraw approval" : "Decline"}
                            </Button>
                          )}
                        </div>
                      </Panel>
                    </li>
                  );
                })}
              </ul>
            )
          }
        </Load>
      ) : (
        <Load q={quals}>
          {(qs) =>
            qs.length === 0 ? (
              <Empty title="No qualifications in progress">
                They start once you approve an applicant.
              </Empty>
            ) : (
              <Table
                caption="Qualifications"
                head={["Instructor", "Module", "Test", "Practice lesson", "Status", ""]}
              >
                {qs.map((q) => (
                  <tr key={q.id}>
                    <td className="font-medium">{q.person?.full_name}</td>
                    <td>{q.modules?.title}</td>
                    <td>{q.test_score === null ? "Not taken" : `${q.test_score}%`}</td>
                    <td>{q.rubric_score === null ? "Not scored" : `${q.rubric_score}%`}</td>
                    <td>
                      <Status s={q.status} />
                    </td>
                    <td className="text-right">
                      {q.status === "pending_review" && (
                        <Button size="sm" onClick={() => setOpen({ kind: "score", q })}>
                          Score lesson
                        </Button>
                      )}
                      {q.status === "qualified" && (
                        <Button
                          size="sm"
                          variant="outline"
                          onClick={() => setOpen({ kind: "revoke", q })}
                        >
                          Withdraw
                        </Button>
                      )}
                    </td>
                  </tr>
                ))}
              </Table>
            )
          }
        </Load>
      )}
      {(open?.kind === "approve" || open?.kind === "reject") && (
        <FormModal
          title={
            open.kind === "approve"
              ? `Approve ${open.a.person?.full_name}?`
              : `Decline ${open.a.person?.full_name}?`
          }
          note={
            open.kind === "approve"
              ? "They can then study the lesson materials and take the qualification test."
              : "They will see your note and can apply again."
          }
          button={open.kind === "approve" ? "Approve" : "Decline"}
          danger={open.kind === "reject"}
          onClose={() => setOpen(null)}
          run={(f) =>
            rpc("admin_review_application", {
              p_application: open.a.id,
              p_approve: open.kind === "approve",
              p_note: f.note,
            })
          }
        >
          <Field label="Note to the applicant">
            {(p) => (
              <Textarea
                {...p}
                name="note"
                rows={3}
                maxLength={1000}
                required={open.kind === "reject"}
              />
            )}
          </Field>
        </FormModal>
      )}
      {open?.kind === "score" && (
        <FormModal
          title={`Score ${open.q.person?.full_name}'s practice lesson`}
          note="Use the teaching-quality rubric in the module materials. To qualify: both written exercises passed, an average of 3, no 1s, and at least 3 for data protection."
          button="Save result"
          done="Result saved."
          onClose={() => setOpen(null)}
          run={(f) =>
            rpc("admin_review_qualification", {
              p_qualification: open.q.id,
              p_action: f.decision,
              p_scores: {
                ...Object.fromEntries(RUBRIC.map((r) => [r, Number(f[r])])),
                ...Object.fromEntries(EXERCISES.map(([k]) => [k, f[k] === "yes"])),
              },
              p_note: f.note,
            })
          }
        >
          <div className="grid gap-4 sm:grid-cols-2">
            {EXERCISES.map(([k, label]) => (
              <Field key={k} label={label}>
                {(p) => (
                  <Select {...p} name={k} required defaultValue="">
                    <option value="" disabled>
                      Choose
                    </option>
                    <option value="yes">Passed</option>
                    <option value="no">Not passed</option>
                  </Select>
                )}
              </Field>
            ))}
            {RUBRIC.map((r) => (
              <Field key={r} label={r}>
                {(p) => (
                  <Select {...p} name={r} required defaultValue="">
                    <option value="" disabled>
                      Score
                    </option>
                    <option value="4">4, excellent</option>
                    <option value="3">3, meets the standard</option>
                    <option value="2">2, developing</option>
                    <option value="1">1, not ready</option>
                  </Select>
                )}
              </Field>
            ))}
          </div>
          <Field label="Decision" hint="After a “not yet”, they can try again in 7 days.">
            {(p) => (
              <Select {...p} name="decision" required defaultValue="">
                <option value="" disabled>
                  Choose
                </option>
                <option value="qualify">Qualified to teach</option>
                <option value="retry">Not yet</option>
              </Select>
            )}
          </Field>
          <Field label="Feedback the instructor will see">
            {(p) => <Textarea {...p} name="note" rows={3} maxLength={1000} />}
          </Field>
        </FormModal>
      )}
      {open?.kind === "revoke" && (
        <FormModal
          title="Withdraw this qualification?"
          note="They stop appearing for new bookings. Sessions already booked are not changed."
          button="Withdraw"
          danger
          onClose={() => setOpen(null)}
          run={(f) =>
            rpc("admin_review_qualification", {
              p_qualification: open.q.id,
              p_action: "revoke",
              p_scores: {},
              p_note: f.note,
            })
          }
        >
          <Field label="Reason the instructor will see">
            {(p) => <Textarea {...p} name="note" rows={3} required maxLength={1000} />}
          </Field>
        </FormModal>
      )}
    </Page>
  );
}
