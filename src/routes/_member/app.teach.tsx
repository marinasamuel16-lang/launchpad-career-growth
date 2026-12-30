import { createFileRoute, Link } from "@tanstack/react-router";
import { useState, type FormEvent } from "react";
import { db } from "@/integrations/supabase/client";
import { rpc, useAction, useMe, useModules, useRows, type Me, type Module } from "@/lib/api";
import { date } from "@/lib/format";
import { AssessmentRow, Materials, useAttempts, type Assessment } from "@/components/curriculum";
import { Busy, Check, Empty, Field, Load, Page, Panel, Status } from "@/components/kit";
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
    <Page title="Teaching" intro="Get approved, qualify on a module, then set your hours.">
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
  const [picked, setPicked] = useState<string[]>([]);
  const send = useAction(
    (f: Record<string, string>) =>
      rpc("apply_to_teach", {
        p_motivation: f.motivation,
        p_experience: f.experience,
        p_modules: picked,
      }),
    "Application sent.",
  );
  return (
    <Panel
      title={a ? "Apply again" : "Apply to teach"}
      note={
        a?.review_note
          ? `Note from LaunchPad: ${a.review_note}`
          : "It takes a few minutes. We review every application."
      }
    >
      <form
        className="space-y-5"
        onSubmit={(e: FormEvent<HTMLFormElement>) => {
          e.preventDefault();
          send.mutate(Object.fromEntries(new FormData(e.currentTarget)) as Record<string, string>);
        }}
      >
        <fieldset className="space-y-3">
          <legend className="mb-2 text-sm font-medium">
            Which modules would you like to teach?
          </legend>
          {(mods.data ?? []).map((m) => (
            <Check
              key={m.id}
              checked={picked.includes(m.id)}
              onChange={(v) => setPicked(v ? [...picked, m.id] : picked.filter((x) => x !== m.id))}
            >
              {m.title}
            </Check>
          ))}
        </fieldset>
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
        <Busy type="submit" busy={send.isPending}>
          Send application
        </Busy>
      </form>
    </Panel>
  );
}
function Qualify({ me }: { me: Me }) {
  const mods = useModules();
  const quals = useRows<Qual[]>(["quals", me.id], () =>
    db().from("instructor_qualifications").select("*").eq("user_id", me.id),
  );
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
      <Load q={quals}>
        {(qs) => (
          <>
            {(mods.data ?? [])
              .filter((m) => m.status === "published")
              .map((m) => (
                <ModuleCard key={m.id} m={m} q={qs.find((x) => x.module_id === m.id)} />
              ))}
          </>
        )}
      </Load>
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
function ModuleCard({ m, q }: { m: Module; q?: Qual }) {
  const v = m.module_versions?.find((x) => x.is_current)?.id ?? "";
  const [show, setShow] = useState(false);
  const as = useRows<Assessment[]>(
    ["qualtest", v],
    () => db().from("assessments").select("*").eq("version_id", v).eq("kind", "qualification"),
    !!v,
  );
  const attempts = useAttempts();
  const steps: [string, boolean][] = [
    ["Study the lesson materials", !!q],
    ["Pass the qualification test", ["pending_review", "qualified"].includes(q?.status ?? "")],
    ["Pass two written exercises and a scored practice lesson", q?.status === "qualified"],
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
          {show ? "Hide lesson materials" : "Show lesson materials"}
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
