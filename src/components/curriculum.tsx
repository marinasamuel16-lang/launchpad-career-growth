import { useState, type ReactNode } from "react";
import ReactMarkdown from "react-markdown";
import remarkGfm from "remark-gfm";
import { toast } from "sonner";
import { db } from "@/integrations/supabase/client";
import { rows, rpc, useAction, useRows } from "@/lib/api";
import { date, downloadFile, label } from "@/lib/format";
import { Busy, Empty, Load, Modal, Status } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { cn } from "@/lib/utils";

type Material = {
  id: string;
  kind: string;
  title: string;
  audience: string;
  file_name: string | null;
  mime: string | null;
  after_session: boolean;
  has_text: boolean;
  sort: number;
};
async function open(m: Material) {
  try {
    const [f] = await rows<{ content_base64: string }[]>(
      db().from("material_files").select("content_base64").eq("material_id", m.id),
    );
    if (!f) throw new Error("This file isn't available.");
    downloadFile(
      m.file_name ?? m.title,
      m.mime ?? "application/octet-stream",
      Uint8Array.from(atob(f.content_base64), (c) => c.charCodeAt(0)),
    );
  } catch (e) {
    toast.error((e as Error).message);
  }
}
/** Wide tables scroll on their own, so keyboard users need to be able to reach them. */
const ScrollTable = ({ children }: { children?: ReactNode }) => (
  <div tabIndex={0} role="region" aria-label="Table" className="relative overflow-x-auto">
    <table>{children}</table>
  </div>
);
export function Materials({ version, emptyText }: { version: string; emptyText?: string }) {
  const q = useRows<Material[]>(["materials", version], () =>
    db()
      .from("module_materials")
      .select("id,kind,title,audience,file_name,mime,after_session,sort")
      .eq("version_id", version)
      .order("sort"),
  );
  const [show, setShow] = useState<Material | null>(null);
  const text = useRows<{ body_md: string | null }[]>(
    ["material", show?.id],
    () => db().from("module_materials").select("body_md").eq("id", show!.id),
    !!show,
  );
  return (
    <>
      <Load q={q}>
        {(ms) =>
          ms.length === 0 ? (
            <Empty title="No materials yet">{emptyText}</Empty>
          ) : (
            <ul className="divide-y rounded-xl border bg-card">
              {ms.map((m) => {
                const readable = !m.file_name || /\.md$/i.test(m.file_name);
                return (
                  <li
                    key={m.id}
                    className="flex items-center justify-between gap-4 px-4 py-3 sm:px-5"
                  >
                    <div className="min-w-0">
                      <p className="font-medium">{m.title}</p>
                      <p className="text-sm text-muted-foreground">
                        {label(m.kind)}
                        {m.audience === "instructor" ? ", instructors only" : ""}
                      </p>
                    </div>
                    {readable ? (
                      <Button variant="outline" size="sm" onClick={() => setShow(m)}>
                        Read<span className="sr-only"> {m.title}</span>
                      </Button>
                    ) : (
                      <Button variant="outline" size="sm" onClick={() => open(m)}>
                        Download<span className="sr-only"> {m.title}</span>
                      </Button>
                    )}
                  </li>
                );
              })}
            </ul>
          )
        }
      </Load>
      <Modal open={!!show} onClose={() => setShow(null)} title={show?.title ?? ""}>
        <Load q={text}>
          {(t) => (
            <div className="prose-lp min-w-0 text-[0.95rem]">
              <ReactMarkdown remarkPlugins={[remarkGfm]} components={{ table: ScrollTable }}>
                {t[0]?.body_md ?? "This document is empty."}
              </ReactMarkdown>
            </div>
          )}
        </Load>
      </Modal>
    </>
  );
}

export type Assessment = {
  id: string;
  kind: "pre" | "post" | "practical" | "qualification";
  title: string;
  instructions: string;
  pass_percent: number;
  version_id: string;
};
type Question = {
  id: string;
  position: number;
  prompt: string;
  type: "single" | "multi" | "short";
  options: string[];
};
type Attempt = {
  id: string;
  percent: number;
  passed: boolean;
  created_at: string;
  assessment_id: string;
};
type Result = {
  score: number;
  max: number;
  percent: number;
  passed: boolean;
  missed_required: boolean;
  results: { question_id: string; correct: boolean; explanation: string }[] | null;
};
export const useAttempts = (booking?: string) =>
  useRows<Attempt[]>(["attempts", booking ?? "all"], () => {
    const q = db()
      .from("assessment_attempts")
      .select("id,percent,passed,created_at,assessment_id")
      .order("created_at", { ascending: false });
    return booking ? q.eq("booking_id", booking) : q;
  });

export function AssessmentRow({
  a,
  booking,
  attempts,
  about,
}: {
  a: Assessment;
  booking?: string;
  attempts: Attempt[];
  about: string;
}) {
  const [open, setOpen] = useState(false);
  const last = attempts.find((t) => t.assessment_id === a.id);
  return (
    <li className="flex flex-wrap items-center justify-between gap-4 px-4 py-4 sm:px-5">
      <div className="min-w-0">
        <p className="font-medium">{a.title}</p>
        <p className="text-sm text-muted-foreground">
          {last ? `Last result ${last.percent}% on ${date(last.created_at)}` : about}
        </p>
      </div>
      <div className="flex items-center gap-3">
        {last && a.pass_percent > 0 && (
          <Status s={last.passed ? "completed" : "in_progress"}>
            {last.passed ? "Passed" : "Not passed yet"}
          </Status>
        )}
        <Button size="sm" variant={last ? "outline" : "default"} onClick={() => setOpen(true)}>
          {last ? "Take again" : "Start"}
          <span className="sr-only">: {a.title}</span>
        </Button>
      </div>
      {open && <Take a={a} booking={booking} onClose={() => setOpen(false)} />}
    </li>
  );
}
function Take({ a, booking, onClose }: { a: Assessment; booking?: string; onClose: () => void }) {
  const q = useRows<Question[]>(["questions", a.id], () =>
    db()
      .from("assessment_questions")
      .select("id,position,prompt,type,options")
      .eq("assessment_id", a.id)
      .order("position"),
  );
  const [answers, setAnswers] = useState<Record<string, number[] | string>>({});
  const [result, setResult] = useState<Result | null>(null);
  const send = useAction(
    () =>
      rpc<Result>("submit_assessment", {
        p_assessment: a.id,
        p_booking: booking ?? null,
        p_answers: answers,
      }),
    undefined,
    (r) => setResult(r as Result),
  );
  const done = (x: Question) => {
    const v = answers[x.id];
    return typeof v === "string" ? v.trim() !== "" : !!v?.length;
  };
  return (
    <Modal
      open
      onClose={onClose}
      title={a.title}
      note={
        result
          ? undefined
          : a.instructions ||
            (a.pass_percent > 0
              ? `You need ${a.pass_percent}% to pass.`
              : "There is no pass mark. This helps your instructor start at the right level.")
      }
    >
      <Load q={q}>
        {(qs) => (
          <form
            className="space-y-7"
            onSubmit={(e) => {
              e.preventDefault();
              send.mutate();
            }}
          >
            {result && (
              <div
                role="status"
                className={cn(
                  "rounded-lg p-4",
                  result.passed || a.pass_percent === 0
                    ? "bg-positive-soft text-positive"
                    : "bg-caution-soft text-caution",
                )}
              >
                <p className="tnum text-lg font-semibold">
                  {result.score} of {result.max} correct ({result.percent}%)
                </p>
                {a.kind === "qualification" && (
                  <p className="mt-1 text-sm">
                    {result.passed
                      ? "You passed the test. LaunchPad will now arrange your two written exercises and a scored practice lesson."
                      : result.missed_required
                        ? "You missed a data-protection question that every instructor must get right. Review the material. You can try again in 7 days."
                        : "Review the material. You can try again in 7 days."}
                  </p>
                )}
              </div>
            )}
            {qs.map((x, i) => {
              const r = result?.results?.find((z) => z.question_id === x.id);
              const v = answers[x.id];
              return (
                <fieldset key={x.id} disabled={!!result}>
                  <legend className="font-medium">
                    {i + 1}. {x.prompt}
                    {x.type === "multi" && (
                      <span className="font-normal text-muted-foreground">
                        {" "}
                        Choose all that apply.
                      </span>
                    )}
                  </legend>
                  {x.type === "short" ? (
                    <Input
                      aria-label={`Answer to question ${i + 1}`}
                      className="mt-3"
                      value={(v as string) ?? ""}
                      onChange={(e) => setAnswers({ ...answers, [x.id]: e.target.value })}
                      maxLength={200}
                    />
                  ) : (
                    <div className="mt-2 space-y-1">
                      {x.options.map((o, k) => {
                        const on = Array.isArray(v) && v.includes(k);
                        return (
                          <label
                            key={k}
                            className={cn(
                              "flex min-h-11 cursor-pointer items-center gap-3 rounded-md px-3 py-2 hover:bg-accent",
                              on && "bg-accent",
                            )}
                          >
                            <input
                              type={x.type === "multi" ? "checkbox" : "radio"}
                              name={x.id}
                              checked={on}
                              className="size-4 shrink-0 accent-primary"
                              onChange={() =>
                                setAnswers({
                                  ...answers,
                                  [x.id]:
                                    x.type === "multi"
                                      ? on
                                        ? (v as number[]).filter((n) => n !== k)
                                        : [...((v as number[]) ?? []), k]
                                      : [k],
                                })
                              }
                            />
                            {o}
                          </label>
                        );
                      })}
                    </div>
                  )}
                  {r && (
                    <p
                      className={cn(
                        "mt-2 text-sm",
                        r.correct ? "text-positive" : "text-destructive",
                      )}
                    >
                      <strong>{r.correct ? "Correct." : "Not quite."}</strong>{" "}
                      <span className="text-foreground">{r.explanation}</span>
                    </p>
                  )}
                </fieldset>
              );
            })}
            <div className="flex justify-end gap-2">
              {result ? (
                <Button type="button" onClick={onClose}>
                  Close
                </Button>
              ) : (
                <>
                  <Button type="button" variant="outline" onClick={onClose}>
                    Not now
                  </Button>
                  <Busy type="submit" busy={send.isPending} disabled={!qs.every(done)}>
                    Submit answers
                  </Busy>
                </>
              )}
            </div>
          </form>
        )}
      </Load>
    </Modal>
  );
}
