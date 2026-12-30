import { createFileRoute, Link } from "@tanstack/react-router";
import { useState, type FormEvent } from "react";
import { db } from "@/integrations/supabase/client";
import {
  rpc,
  useAction,
  useMe,
  useModules,
  useRows,
  useSettings,
  type Me,
  type Module,
} from "@/lib/api";
import { date } from "@/lib/format";
import { AssessmentRow, Materials, useAttempts, type Assessment } from "@/components/curriculum";
import {
  Projects,
  ShowcaseFields,
  useShowcase,
  type Approach,
  type Project,
  type Showcase,
} from "@/components/showcase";
import { Input } from "@/components/ui/input";
import { Busy, Check, DataRules, Empty, Field, Load, Page, Panel, Status } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/textarea";

export const Route = createFileRoute("/_member/app/teach")({ component: Teach });
type Qual = {
  id: string;
  module_id: string;
  status: string;
  test_score: number | null;
  rubric_score: number | null;
  review_note: string;
};
type App = { status: string; review_note: string; motivation: string; experience: string };
function Teach() {
  const { data: me } = useMe();
  const app = useRows<App | null>(["application", me!.id], () =>
    db().from("instructor_applications").select("*").eq("user_id", me!.id).maybeSingle(),
  );
  if (me!.kind !== "eic")
    return (
      <Page title="Teaching">
        <Empty title="Teaching is open to students and early-career members" />
      </Page>
    );
  return (
    <Page
      title="Teaching"
      intro="Show what you have built, pass the test and practice lesson, then teach it your way."
    >
      <Load q={app}>
        {(a) => (
          <>
            {!a || a.status === "rejected" ? (
              <Apply a={a} />
            ) : a.status === "submitted" ? (
              <Panel title="Your application is being reviewed" action={<Status s="submitted" />}>
                <p className="text-muted-foreground">
                  We will notify you here when there is a decision.
                </p>
              </Panel>
            ) : (
              <Qualify me={me!} />
            )}
          </>
        )}
      </Load>
    </Page>
  );
}
function Apply({ a }: { a: App | null }) {
  const mods = useModules();
  const { data: rules } = useSettings();
  const demo = rules?.environment === "demo";
  const s = useShowcase();
  const [agreed, setAgreed] = useState(false);
  const send = useAction(async (f: FormData) => {
    if (!s.approaches.length) throw new Error("Choose at least one module to teach.");
    const file = f.get("resume") as File | null;
    if (!demo && file && file.size > 3_000_000)
      throw new Error("That file is too large. Please use a PDF under 3 MB.");
    await rpc("apply_to_teach", {
      p_motivation: f.get("motivation"),
      p_experience: f.get("experience"),
      p_projects: s.projects,
      p_approaches: s.approaches,
      p_agreed: agreed,
      p_resume_name: demo ? null : file?.name,
      p_resume: demo || !file ? null : await base64(file),
    });
  }, "Application sent.");
  return (
    <Panel
      title={a ? "Apply again" : "Apply to teach"}
      note={
        a?.review_note
          ? `Note from LaunchPad: ${a.review_note}`
          : "Show us what you can do. LaunchPad reads every resume and looks at every project."
      }
    >
      <form
        className="space-y-8"
        onSubmit={(e: FormEvent<HTMLFormElement>) => {
          e.preventDefault();
          send.mutate(new FormData(e.currentTarget));
        }}
      >
        {demo ? (
          <p className="rounded-lg bg-muted p-3 text-sm">
            This is the demonstration, so it attaches a fictional sample resume. Please don't type
            real personal details.
          </p>
        ) : (
          <Field
            label="Your resume"
            hint="A PDF under 3 MB. Only you and LaunchPad can open it. Professionals and companies never see it."
          >
            {(p) => (
              <Input {...p} name="resume" type="file" accept="application/pdf,.pdf" required />
            )}
          </Field>
        )}
        <Load q={mods}>
          {(ms) => <ShowcaseFields modules={ms.filter((m) => m.status === "published")} s={s} />}
        </Load>
        <Field label="Why do you want to teach on Exchange?">
          {(p) => (
            <Textarea
              {...p}
              name="motivation"
              required
              minLength={20}
              maxLength={2000}
              rows={4}
              defaultValue={a?.motivation}
            />
          )}
        </Field>
        <Field label="What have you done with these tools, and have you taught or tutored before?">
          {(p) => (
            <Textarea
              {...p}
              name="experience"
              required
              minLength={20}
              maxLength={2000}
              rows={4}
              defaultValue={a?.experience}
            />
          )}
        </Field>
        <div className="space-y-4 rounded-lg bg-muted p-4">
          <DataRules />
          <Check checked={agreed} onChange={setAgreed}>
            I will follow these rules whenever I teach.
          </Check>
        </div>
        <Busy type="submit" busy={send.isPending} disabled={!agreed}>
          Send application
        </Busy>
      </form>
    </Panel>
  );
}
const base64 = (file: File) =>
  new Promise<string>((ok, fail) => {
    const r = new FileReader();
    r.onload = () => ok(String(r.result).split(",")[1] ?? "");
    r.onerror = () => fail(new Error("We couldn't read that file. Please try another."));
    r.readAsDataURL(file);
  });

function EditShowcase({
  modules,
  start,
  onClose,
}: {
  modules: Module[];
  start: Showcase;
  onClose: () => void;
}) {
  const s = useShowcase(start);
  const save = useAction(
    () => rpc("save_showcase", { p_projects: s.projects, p_approaches: s.approaches }),
    "Saved.",
    onClose,
  );
  return (
    <Panel
      title="Edit projects and teaching"
      note="Changes show right away. A module you add opens for booking once you pass its test and practice lesson."
    >
      <form
        className="space-y-8"
        onSubmit={(e) => {
          e.preventDefault();
          save.mutate();
        }}
      >
        <ShowcaseFields modules={modules} locked={start.approaches.map((a) => a.module_id)} s={s} />
        <div className="flex gap-2">
          <Busy type="submit" busy={save.isPending}>
            Save
          </Busy>
          <Button type="button" variant="outline" onClick={onClose}>
            Back
          </Button>
        </div>
      </form>
    </Panel>
  );
}
function Qualify({ me }: { me: Me }) {
  const mods = useModules();
  const [edit, setEdit] = useState(false);
  const show = useRows<[Project[], Approach[], Qual[]]>(["showcase", me.id], async () => {
    const [p, a, u] = await Promise.all([
      db()
        .from("instructor_projects")
        .select("title,summary,link")
        .eq("user_id", me.id)
        .order("sort"),
      db().from("teaching_approaches").select("module_id,title,approach").eq("user_id", me.id),
      db().from("instructor_qualifications").select("*").eq("user_id", me.id),
    ]);
    return { data: [p.data, a.data, u.data], error: p.error ?? a.error ?? u.error };
  });
  const resume = useRows<{ file_name: string; uploaded_at: string }[]>(["my_resume", me.id], () =>
    db().from("instructor_resumes").select("file_name,uploaded_at").eq("user_id", me.id),
  );
  const drop = useAction(() => rpc("delete_resume"), "Your resume is deleted.");
  const published = (mods.data ?? []).filter((m) => m.status === "published");
  const evals = useRows<{ id: string; percent: number; notes: string; created_at: string }[]>(
    ["evals", me.id],
    () =>
      db()
        .from("teaching_evaluations")
        .select("id,percent,notes,created_at")
        .eq("instructor_id", me.id)
        .order("created_at", { ascending: false }),
  );
  return (
    <>
      <Load q={show}>
        {([projects, approaches, quals]) =>
          edit ? (
            <EditShowcase
              modules={published}
              start={{ projects, approaches }}
              onClose={() => setEdit(false)}
            />
          ) : (
            <>
              {published.map((m) => (
                <ModuleCard
                  key={m.id}
                  m={m}
                  q={quals.find((x) => x.module_id === m.id)}
                  mine={approaches.find((x) => x.module_id === m.id)}
                  onEdit={() => setEdit(true)}
                />
              ))}
              <Panel
                title="Your projects"
                note="Professionals see these when they choose an instructor."
                action={
                  <Button variant="outline" onClick={() => setEdit(true)}>
                    Edit projects and teaching
                  </Button>
                }
              >
                {projects.length ? (
                  <Projects items={projects} />
                ) : (
                  <p className="text-muted-foreground">No projects yet.</p>
                )}
              </Panel>
            </>
          )
        }
      </Load>
      {!!resume.data?.length && !edit && (
        <Panel title="Your resume" note="Only you and LaunchPad can open it.">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <p className="text-sm">
              {resume.data[0].file_name}, added {date(resume.data[0].uploaded_at)}
            </p>
            <Busy size="sm" variant="outline" busy={drop.isPending} onClick={() => drop.mutate()}>
              Delete resume
            </Busy>
          </div>
        </Panel>
      )}
      {!!evals.data?.length && (
        <Panel title="Practice lesson feedback">
          <ul className="space-y-4">
            {evals.data.map((e) => (
              <li key={e.id}>
                <p className="font-medium">
                  {e.percent}% on {date(e.created_at)}
                </p>
                {e.notes && <p className="text-muted-foreground">{e.notes}</p>}
              </li>
            ))}
          </ul>
        </Panel>
      )}
    </>
  );
}
function ModuleCard({
  m,
  q,
  mine,
  onEdit,
}: {
  m: Module;
  q?: Qual;
  mine?: Approach;
  onEdit: () => void;
}) {
  const v = m.module_versions?.find((x) => x.is_current)?.id ?? "";
  const [show, setShow] = useState(false);
  const as = useRows<Assessment[]>(
    ["qualtest", v],
    () => db().from("assessments").select("*").eq("version_id", v).eq("kind", "qualification"),
    !!v,
  );
  const attempts = useAttempts();
  const steps: [string, boolean][] = [
    ["Plan your own session", !!mine],
    ["Pass the qualification test", ["pending_review", "qualified"].includes(q?.status ?? "")],
    ["Pass the written exercises and teach a scored practice lesson", q?.status === "qualified"],
  ];
  return (
    <Panel
      title={m.title}
      action={q ? <Status s={q.status} /> : <Status s="none">Not started</Status>}
    >
      <ol className="mb-6 grid gap-3 text-sm sm:grid-cols-3">
        {steps.map(([t, ok], i) => (
          <li key={t} className={"border-t-2 pt-2 " + (ok ? "border-positive" : "border-border")}>
            <span className="text-muted-foreground">
              Step {i + 1}
              {ok ? ", done" : ""}
            </span>
            <span className="block font-medium">{t}</span>
          </li>
        ))}
      </ol>
      <div className="mb-6 grid gap-6 text-sm md:grid-cols-2">
        <div>
          <h3 className="font-medium">Your session</h3>
          {mine ? (
            <>
              <p className="mt-1 font-medium">{mine.title}</p>
              <p className="whitespace-pre-wrap">{mine.approach}</p>
            </>
          ) : (
            <>
              <p className="mt-1 text-muted-foreground">
                You haven't said how you would teach this one.
              </p>
              <Button size="sm" variant="outline" className="mt-2" onClick={onEdit}>
                Plan your session
              </Button>
            </>
          )}
        </div>
        <div>
          <h3 className="font-medium">By the end, the professional can</h3>
          <ul className="mt-1 list-disc space-y-0.5 pl-5">
            {m.objectives.map((o) => (
              <li key={o}>{o}</li>
            ))}
          </ul>
        </div>
      </div>
      {q?.review_note && (
        <p className="mb-4 rounded-lg bg-muted p-3 text-sm">LaunchPad: {q.review_note}</p>
      )}
      <Load q={as}>
        {(list) =>
          list.length ? (
            <ul className="mb-4 rounded-xl border">
              {list.map((a) => (
                <AssessmentRow
                  key={a.id}
                  a={a}
                  attempts={attempts.data ?? []}
                  about={`Pass mark ${a.pass_percent}%`}
                />
              ))}
            </ul>
          ) : (
            <p className="mb-4 text-sm text-muted-foreground">
              The qualification test isn't published yet.
            </p>
          )
        }
      </Load>
      <div className="flex flex-wrap gap-2">
        <Button variant="outline" aria-expanded={show} onClick={() => setShow(!show)}>
          {show ? "Hide the prep kit" : "Show the prep kit"}
        </Button>
        {q?.status === "qualified" && (
          <Button asChild variant="outline">
            <Link to="/app/availability">Set your hours</Link>
          </Button>
        )}
      </div>
      {show && (
        <div className="mt-4">
          <Materials version={v} />
        </div>
      )}
    </Panel>
  );
}
