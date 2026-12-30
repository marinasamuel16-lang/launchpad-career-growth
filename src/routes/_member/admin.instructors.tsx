import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { db } from "@/integrations/supabase/client";
import { toast } from "sonner";
import { rows, rpc, useAction, useModules, useRows, useSettings, type Person } from "@/lib/api";
import { date, downloadFile } from "@/lib/format";
import { Projects, type Approach, type Project } from "@/components/showcase";
import { FormModal } from "@/components/forms";
import {
  Busy,
  Check,
  Empty,
  Field,
  Load,
  Modal,
  Page,
  Panel,
  Select,
  Status,
  Table,
  Tabs,
} from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/textarea";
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
  user_id: string;
  module_id: string;
  review_note: string;
  status: string;
  test_score: number | null;
  rubric_score: number | null;
  updated_at: string;
  person: Person | null;
  modules: { title: string } | null;
  module_versions: { lesson_standard: { scores: string[]; exercises: string[] } } | null;
};
export const Route = createFileRoute("/_member/admin/instructors")({ component: Instructors });
const standard = (q: Qual) => q.module_versions?.lesson_standard ?? { scores: [], exercises: [] };
type Resume = { user_id: string; file_name: string };
async function resume(user: string) {
  try {
    const [f] = await rows<{ file_name: string; content_base64: string }[]>(
      db().from("instructor_resumes").select("file_name,content_base64").eq("user_id", user),
    );
    if (!f) throw new Error("This resume was deleted.");
    downloadFile(
      f.file_name,
      "application/pdf",
      Uint8Array.from(atob(f.content_base64), (c) => c.charCodeAt(0)),
    );
  } catch (e) {
    toast.error((e as Error).message);
  }
}
function Instructors() {
  const [tab, setTab] = useState<"apps" | "quals">("apps");
  const [open, setOpen] = useState<
    { kind: "approve" | "reject"; a: App } | { kind: "score" | "revoke"; q: Qual } | null
  >(null);
  const mods = useModules();
  const { data: rules } = useSettings();
  const show = useRows<
    [(Project & { user_id: string })[], (Approach & { user_id: string })[], Resume[]]
  >(["admin_showcase"], async () => {
    const [p, a, r] = await Promise.all([
      db().from("instructor_projects").select("user_id,title,summary,link").order("sort"),
      db().from("teaching_approaches").select("user_id,module_id,title,approach"),
      db().from("instructor_resumes").select("user_id,file_name"),
    ]);
    return { data: [p.data, a.data, r.data], error: p.error ?? a.error ?? r.error };
  });
  const [projects, approaches, resumes] = show.data ?? [[], [], []];
  const title = (id: string) => mods.data?.find((m) => m.id === id)?.title ?? "Module";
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
        "*, person:profiles!instructor_qualifications_user_id_fkey(id,full_name,headline), modules(title), module_versions(lesson_standard)",
      )
      .order("updated_at", { ascending: false }),
  );
  return (
    <Page
      title="Instructors"
      intro="Read each resume and look at the projects. Approved students then pass a test and a practice lesson for each module."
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
                            <dt className="text-muted-foreground">Resume</dt>
                            <dd>
                              {resumes.some((r) => r.user_id === a.user_id) ? (
                                <Button
                                  size="sm"
                                  variant="outline"
                                  onClick={() => resume(a.user_id)}
                                >
                                  Open resume
                                  <span className="sr-only"> of {a.person?.full_name}</span>
                                </Button>
                              ) : (
                                "None on file"
                              )}
                            </dd>
                          </div>
                          <div>
                            <dt className="mb-1 text-muted-foreground">Projects</dt>
                            <dd>
                              <Projects items={projects.filter((p) => p.user_id === a.user_id)} />
                            </dd>
                          </div>
                          <div>
                            <dt className="mb-1 text-muted-foreground">Wants to teach</dt>
                            <dd className="space-y-3">
                              {a.module_ids.map((id) => {
                                const x = approaches.find(
                                  (p) => p.user_id === a.user_id && p.module_id === id,
                                );
                                return (
                                  <div key={id}>
                                    <p className="font-medium">
                                      {title(id)}
                                      {x && `: ${x.title}`}
                                    </p>
                                    {x && <p className="whitespace-pre-wrap">{x.approach}</p>}
                                  </div>
                                );
                              })}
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
              <Empty title="Nobody here yet">They start once you approve an applicant.</Empty>
            ) : (
              <Table
                caption="Qualifications"
                head={["Instructor", "Module and session", "Test", "Practice lesson", "Status", ""]}
              >
                {qs.map((q) => (
                  <tr key={q.id}>
                    <td className="font-medium">{q.person?.full_name}</td>
                    <td>
                      {q.modules?.title}
                      <span className="block text-sm text-muted-foreground">
                        {
                          approaches.find(
                            (x) => x.user_id === q.user_id && x.module_id === q.module_id,
                          )?.title
                        }
                      </span>
                    </td>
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
              ? "They can then use the prep kit and take the qualification test."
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
          note="Use the scoring guide in the module materials. Judge whether the professional could solve their task again alone, not the method. To qualify: every written exercise passed, an average of 3, no 1s, and at least 3 on the first line, data rules."
          button="Save result"
          done="Result saved."
          onClose={() => setOpen(null)}
          run={(f) =>
            rpc("admin_review_qualification", {
              p_qualification: open.q.id,
              p_action: f.decision,
              p_scores: {
                ...Object.fromEntries(standard(open.q).scores.map((r) => [r, Number(f[r])])),
                ...Object.fromEntries(standard(open.q).exercises.map((k) => [k, f[k] === "yes"])),
              },
              p_note: f.note,
            })
          }
        >
          {approaches
            .filter((x) => x.user_id === open.q.user_id && x.module_id === open.q.module_id)
            .map((x) => (
              <div key={x.module_id} className="rounded-lg bg-muted p-3 text-sm">
                <p className="font-medium">{x.title}</p>
                <p className="whitespace-pre-wrap">{x.approach}</p>
              </div>
            ))}
          <div className="grid gap-4 sm:grid-cols-2">
            {standard(open.q).exercises.map((k) => (
              <Field key={k} label={`Written exercise: ${k.toLowerCase()}`}>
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
            {standard(open.q).scores.map((r) => (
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
          title={`Stop ${open.q.person?.full_name} teaching this module?`}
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
