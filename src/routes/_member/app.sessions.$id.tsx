import { createFileRoute, Link } from "@tanstack/react-router";
import { useState, type ReactNode } from "react";
import { toast } from "sonner";
import { db } from "@/integrations/supabase/client";
import {
  BOOKING,
  rpc,
  useAction,
  useMe,
  useRows,
  useSettings,
  type Booking,
  type Me,
} from "@/lib/api";
import { label, minutes, money, time, when } from "@/lib/format";
import {
  Busy,
  Check,
  DataRules,
  Empty,
  Facts,
  Field,
  Load,
  Modal,
  Page,
  Panel,
  Select,
  Status,
} from "@/components/kit";
import { ANSWERS, NOTE, PROBLEM, sessionPlan } from "@/lib/model";
import { LimitFacts } from "@/components/limits";
import { Materials } from "@/components/curriculum";
import { SessionStatus } from "@/components/sessions";
import { SlotPicker } from "@/components/slots";
import { FormBox, PrepDialog } from "@/components/forms";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";

export const Route = createFileRoute("/_member/app/sessions/$id")({ component: Detail });
type Event = { id: number; event: string; detail: string; created_at: string };
type Review = {
  id: string;
  author_role: string;
  author_id: string;
  rating: number;
  confidence_before: number | null;
  confidence_after: number | null;
  feedback: string;
  solved: string | null;
  can_repeat: string | null;
};
const useNote = (booking: string) =>
  useRows<{ note: Record<string, string> } | null>(["solution_note", booking], () =>
    db().from("solution_notes").select("note").eq("booking_id", booking).maybeSingle(),
  );
type Dialogs =
  | "accept"
  | "decline"
  | "cancel"
  | "move"
  | "link"
  | "stop"
  | "dispute"
  | "review"
  | "absent"
  | "note"
  | null;

function Detail() {
  const { id } = Route.useParams();
  const { data: me } = useMe();
  const q = useRows<Booking | null>(["booking", id], () =>
    db().from("bookings").select(BOOKING).eq("id", id).maybeSingle(),
  );
  return (
    <Load q={q}>
      {(b) =>
        b ? (
          <Session b={b} me={me!} />
        ) : (
          <Page title="Session not found">
            <Empty
              title="This session doesn't exist or isn't yours"
              action={
                <Button asChild>
                  <Link to="/app/sessions">Your sessions</Link>
                </Button>
              }
            />
          </Page>
        )
      }
    </Load>
  );
}
function Session({ b, me }: { b: Booking; me: Me }) {
  const [dialog, setDialog] = useState<Dialogs>(null);
  const { data: s } = useSettings();
  const teaching = b.instructor_id === me.id,
    learning = b.learner_id === me.id,
    other = teaching ? b.learner : b.instructor;
  const now = Date.now(),
    started = Date.parse(b.starts_at) <= now,
    reportable = Date.parse(b.starts_at) + 6e5 <= now;
  const events = useRows<Event[]>(["events", b.id], () =>
    db()
      .from("booking_events")
      .select("id,event,detail,created_at")
      .eq("booking_id", b.id)
      .order("id"),
  );
  const reviews = useRows<Review[]>(["reviews", b.id], () =>
    db().from("session_reviews").select("*").eq("booking_id", b.id),
  );
  const answer = useAction(
    (ok: boolean) => rpc("respond_reschedule", { p_booking: b.id, p_accept: ok }),
    "Saved.",
  );
  const delivered = useAction(
    () => rpc("report_session", { p_booking: b.id, p_outcome: "delivered", p_note: "" }),
    "Session recorded. The professional will be asked if the problem is solved.",
  );
  const mine = reviews.data?.find((r) => r.author_id === me.id),
    about = reviews.data?.find((r) => r.author_role === "learner");
  const canCancel = b.status === "requested" || (b.status === "confirmed" && !started);
  const canDispute =
    ["delivered", "completed", "no_show_learner", "cancelled"].includes(b.status) &&
    now - Date.parse(b.closed_at ?? b.ends_at) < 14 * 864e5;
  return (
    <Page
      title={b.title}
      intro={`${learning ? "With" : "Problem from"} ${other?.full_name ?? "a member"}`}
      action={<SessionStatus b={b} me={me.id} />}
    >
      {b.status === "requested" && teaching && (
        <Callout
          title="Can you solve this problem?"
          text={`Read the problem and the limits below. Accept only if you believe you can solve it within them. ${when(b.starts_at)}, ${minutes(b.starts_at, b.ends_at)} minutes.`}
        >
          <Button onClick={() => setDialog("accept")}>Accept</Button>
          <Button variant="outline" onClick={() => setDialog("decline")}>
            Decline
          </Button>
        </Callout>
      )}
      {b.status === "requested" && learning && (
        <Callout
          title="Waiting for the student"
          text={`${b.credits} credits are held. You will be notified when they answer.`}
        />
      )}
      {b.proposed_start &&
        (b.proposed_by === me.id ? (
          <Callout
            title="You proposed a new time"
            text={`${when(b.proposed_start)}. The session stays at its original time until the other person agrees.`}
          >
            <Busy variant="outline" busy={answer.isPending} onClick={() => answer.mutate(false)}>
              Withdraw proposal
            </Busy>
          </Callout>
        ) : (
          <Callout
            title={`${other?.full_name ?? "The other person"} proposed a new time`}
            text={when(b.proposed_start)}
          >
            <Busy busy={answer.isPending} onClick={() => answer.mutate(true)}>
              Accept new time
            </Busy>
            <Busy variant="outline" busy={answer.isPending} onClick={() => answer.mutate(false)}>
              Keep original
            </Busy>
          </Callout>
        ))}
      {b.status === "confirmed" && reportable && teaching && (
        <Callout
          title="How did the session go?"
          text="Finish the solution note first, then record the session so the credits and your pay can be settled."
        >
          <Busy busy={delivered.isPending} onClick={() => delivered.mutate()}>
            We completed the session
          </Busy>
          <Button variant="outline" onClick={() => setDialog("absent")}>
            The professional didn't come
          </Button>
        </Callout>
      )}
      {b.status === "confirmed" && reportable && learning && (
        <Callout
          title="Did the session take place?"
          text="The student records completion. If they didn't come, tell us."
        >
          <Button variant="outline" onClick={() => setDialog("absent")}>
            The student didn't come
          </Button>
        </Callout>
      )}
      {b.status === "delivered" && learning && !mine && (
        <Callout
          title="Is your problem solved?"
          text={`Read the solution note below, then answer two questions.${s ? ` The session closes by itself after ${s.auto_complete_hours} hours.` : ""}`}
        >
          <Button onClick={() => setDialog("review")}>Answer and finish</Button>
        </Callout>
      )}
      {["delivered", "completed"].includes(b.status) &&
        !mine &&
        (teaching || b.status === "completed") && (
          <Callout
            title={teaching ? "How was this session?" : "Share your review"}
            text={
              teaching
                ? "Only LaunchPad sees your answer."
                : "The student will see your answers and feedback."
            }
          >
            <Button variant="outline" onClick={() => setDialog("review")}>
              Leave a review
            </Button>
          </Callout>
        )}
      {b.needs_resolution && (
        <Callout
          title="LaunchPad is reviewing this session"
          text="Credits and pay will be settled once the review is done."
        />
      )}

      <Panel
        title="Details"
        action={
          b.status === "confirmed" && (
            <Button size="sm" variant="outline" onClick={() => setDialog("link")}>
              {b.meeting_url ? "Change link" : "Add meeting link"}
            </Button>
          )
        }
      >
        <Facts
          items={[
            ["When", when(b.starts_at)],
            ["Length", `${minutes(b.starts_at, b.ends_at)} minutes`],
            [
              teaching ? "Professional" : "Student",
              <>
                {other?.full_name}
                {other?.headline && (
                  <span className="block text-sm font-normal text-muted-foreground">
                    {other.headline}
                  </span>
                )}
              </>,
            ],
            [`Their local time`, other?.timezone ? time(b.starts_at, other.timezone) : null],
            ["Main program", b.software],
            ["Level", label(b.level)],
            ["Credits", b.credits],
            [
              "Meeting link",
              b.meeting_url ? (
                <a
                  href={b.meeting_url}
                  target="_blank"
                  rel="noreferrer noopener"
                  className="text-primary underline"
                >
                  Open the meeting
                </a>
              ) : (
                "Not added yet"
              ),
            ],
            ["Note", b.status_note || null],
          ]}
        />
        <div className="mt-6 flex flex-wrap gap-2 border-t pt-5">
          {b.status === "confirmed" && !started && !b.proposed_start && (
            <Button variant="outline" onClick={() => setDialog("move")}>
              Propose a new time
            </Button>
          )}
          {canCancel && !(b.status === "requested" && teaching) && (
            <Button variant="outline" onClick={() => setDialog("cancel")}>
              Cancel session
            </Button>
          )}
          {started && ["confirmed", "delivered"].includes(b.status) && (
            <Button variant="destructive" onClick={() => setDialog("stop")}>
              Stop and report
            </Button>
          )}
          {canDispute && (
            <Button variant="ghost" onClick={() => setDialog("dispute")}>
              Something isn't right
            </Button>
          )}
        </div>
      </Panel>
      {["requested", "confirmed"].includes(b.status) && (
        <Panel
          title="How the session runs"
          note={
            teaching
              ? "Understand the problem and the limits before you meet. Save the solving for the session."
              : "The student reads your problem before you meet, then solves it with you there."
          }
        >
          <ol className="grid gap-5 sm:grid-cols-2">
            {sessionPlan(minutes(b.starts_at, b.ends_at)).map(([t, d], i) => (
              <li key={t} className="border-t-2 border-primary pt-3 text-sm">
                <p className="font-semibold">
                  {i + 1}. {t}
                </p>
                <p className="mt-1 text-muted-foreground">{d}</p>
              </li>
            ))}
          </ol>
        </Panel>
      )}
      {b.objective && (
        <Panel title="The problem">
          <Facts
            items={PROBLEM.map((x) => [
              x.short,
              x.key === "slow" ? b.objective : b.problem[x.key as keyof Booking["problem"]] || null,
            ])}
          />
        </Panel>
      )}
      {b.limits.programs && (
        <Panel
          title="Digital limits"
          note="The solution has to fit all of these. If your best idea needs something else, redesign it with a tool on this list."
        >
          <LimitFacts programs={b.limits.programs} limits={b.limits} />
        </Panel>
      )}
      {about?.solved && (
        <Callout
          title={
            about.solved === "yes" && about.can_repeat === "yes"
              ? "Problem closed"
              : "Problem still open"
          }
          text={`Solved: ${about.solved}. Could do it again alone: ${about.can_repeat}.`}
        >
          {learning && !(about.solved === "yes" && about.can_repeat === "yes") && (
            <Button asChild variant="outline">
              <Link to="/app/catalog">Book a follow-up</Link>
            </Button>
          )}
        </Callout>
      )}
      {["confirmed", "delivered", "completed"].includes(b.status) && (
        <SolutionNote b={b} solving={teaching} onEdit={() => setDialog("note")} />
      )}
      {b.version_id && !["requested", "declined", "expired", "cancelled"].includes(b.status) && (
        <details className="rounded-xl border bg-card p-5">
          <summary className="cursor-pointer font-semibold">Reference, if you need it</summary>
          <p className="mb-4 mt-1 text-sm text-muted-foreground">
            Optional reading. Nobody has to follow it.
          </p>
          <Materials version={b.version_id} emptyText="Nothing here yet." />
        </details>
      )}
      {about && (teaching || learning) && (
        <Panel title={teaching ? "Feedback for you" : "Your review"}>
          <p className="font-medium">{about.rating} of 5</p>
          {about.confidence_before && (
            <p className="mt-1 text-sm text-muted-foreground">
              Confidence went from {about.confidence_before} to {about.confidence_after} of 5.
            </p>
          )}
          {about.feedback && <p className="mt-3">{about.feedback}</p>}
        </Panel>
      )}
      {teaching && ["delivered", "completed"].includes(b.status) && <Prep b={b} />}
      <Panel title="History">
        <Load q={events}>
          {(es) => (
            <ol className="space-y-2 text-sm">
              {es.map((e) => (
                <li key={e.id} className="flex flex-wrap gap-x-4">
                  <span className="tnum w-40 text-muted-foreground">{when(e.created_at)}</span>
                  <span>
                    {label(e.event)}
                    {e.detail && e.event !== "new time proposed" ? `: ${e.detail}` : ""}
                  </span>
                </li>
              ))}
            </ol>
          )}
        </Load>
      </Panel>
      {dialog && <Dialog kind={dialog} b={b} teaching={teaching} onClose={() => setDialog(null)} />}
    </Page>
  );
}
const Callout = ({
  title,
  text,
  children,
}: {
  title: string;
  text: string;
  children?: ReactNode;
}) => (
  <section className="flex flex-wrap items-center justify-between gap-4 rounded-xl bg-accent p-5">
    <div className="max-w-xl">
      <h2 className="font-semibold">{title}</h2>
      <p className="mt-0.5 text-sm text-muted-foreground">{text}</p>
    </div>
    {children && <div className="flex flex-wrap gap-2">{children}</div>}
  </section>
);
/** The student's half page on how the problem was solved, for the professional to keep. */
function SolutionNote({
  b,
  solving,
  onEdit,
}: {
  b: Booking;
  solving: boolean;
  onEdit: () => void;
}) {
  const q = useNote(b.id);
  const text = (n: Record<string, string>) =>
    NOTE.filter((x) => n[x.key])
      .map((x) => `${x.label}\n${n[x.key]}`)
      .join("\n\n");
  const copy = async (n: Record<string, string>) => {
    try {
      await navigator.clipboard.writeText(text(n));
      toast.success("Note copied.");
    } catch {
      toast.error("We couldn't copy the note. Select the text and copy it instead.");
    }
  };
  return (
    <Load q={q}>
      {(row) => (
        <Panel
          title="Solution note"
          note={
            solving
              ? "Half a page is enough. Use made-up examples only, with nothing confidential."
              : "How the problem was solved, so you can do it again and change it."
          }
          action={
            <div className="flex gap-2">
              {row && (
                <Button size="sm" variant="outline" onClick={() => copy(row.note)}>
                  Copy note
                </Button>
              )}
              {solving && (
                <Button size="sm" variant="outline" onClick={onEdit}>
                  {row ? "Edit note" : "Write the note"}
                </Button>
              )}
            </div>
          }
        >
          {row ? (
            <dl className="space-y-4">
              {NOTE.filter((x) => row.note[x.key]).map((x) => (
                <div key={x.key}>
                  <dt className="font-medium">{x.label}</dt>
                  <dd className="mt-0.5 whitespace-pre-wrap">{row.note[x.key]}</dd>
                </div>
              ))}
            </dl>
          ) : (
            <p className="text-muted-foreground">
              {solving
                ? "Fill this in with the professional before you record the session."
                : "The student writes this with you at the end of the session."}
            </p>
          )}
        </Panel>
      )}
    </Load>
  );
}
function Prep({ b }: { b: Booking }) {
  const [open, setOpen] = useState(false);
  const { data: s } = useSettings();
  return (
    <Panel
      title="Preparation time"
      note={`Log required preparation for this session. LaunchPad approves it before it is paid.${s ? ` Teaching pays ${money(s.instructor_rate_cents)} an hour.` : ""}`}
      action={
        <Button size="sm" variant="outline" onClick={() => setOpen(true)}>
          Log preparation
        </Button>
      }
    >
      {open && <PrepDialog booking={b.id} onClose={() => setOpen(false)} />}
      <Link
        to="/app/earnings"
        className="text-sm font-medium text-primary underline-offset-4 hover:underline"
      >
        See your earnings
      </Link>
    </Panel>
  );
}
const Answer = ({ name, label: text }: { name: string; label: string }) => (
  <fieldset>
    <legend className="text-sm font-medium">{text}</legend>
    <div className="mt-2 flex gap-2">
      {ANSWERS.map((a) => (
        <label
          key={a}
          className="relative grid h-11 min-w-20 cursor-pointer place-items-center rounded-md border px-4 font-medium has-[:checked]:border-primary has-[:checked]:bg-primary has-[:checked]:text-primary-foreground has-[:focus-visible]:outline-3 has-[:focus-visible]:outline-ring"
        >
          <input type="radio" name={name} value={a} required className="sr-only" />
          {label(a)}
        </label>
      ))}
    </div>
  </fieldset>
);
const Scale = ({
  name,
  label: text,
  ends,
}: {
  name: string;
  label: string;
  ends: [string, string];
}) => (
  <fieldset>
    <legend className="text-sm font-medium">{text}</legend>
    <div className="mt-2 flex gap-2">
      {[1, 2, 3, 4, 5].map((n) => (
        <label
          key={n}
          className="relative grid size-11 cursor-pointer place-items-center rounded-md border font-medium has-[:checked]:border-primary has-[:checked]:bg-primary has-[:checked]:text-primary-foreground has-[:focus-visible]:outline-3 has-[:focus-visible]:outline-ring"
        >
          <input type="radio" name={name} value={n} required className="sr-only" />
          {n}
        </label>
      ))}
    </div>
    <p className="mt-1 text-xs text-muted-foreground">
      1 is {ends[0]}, 5 is {ends[1]}
    </p>
  </fieldset>
);
function Dialog({
  kind,
  b,
  teaching,
  onClose,
}: {
  kind: Exclude<Dialogs, null>;
  b: Booking;
  teaching: boolean;
  onClose: () => void;
}) {
  const { data: s } = useSettings();
  const [ack, setAck] = useState(false);
  const [slot, setSlot] = useState<string | null>(null);
  const act = useAction(
    ({ fn, args }: { fn: string; args: Record<string, unknown> }) =>
      rpc(fn, { p_booking: b.id, ...args }),
    "Done.",
    onClose,
  );
  const go = (fn: string, args: Record<string, unknown> = {}) => act.mutate({ fn, args });
  const box = { busy: act.isPending, onClose };
  const late =
    !teaching &&
    b.status === "confirmed" &&
    s &&
    Date.parse(b.starts_at) - Date.now() < s.cancel_free_hours * 36e5;
  const charge = late ? Math.ceil((b.credits * s.late_cancel_charge_pct) / 100) : 0;
  switch (kind) {
    case "accept":
      return (
        <Modal open onClose={onClose} title="Accept this session" note={when(b.starts_at)}>
          <FormBox
            {...box}
            button="Accept session"
            disabled={!ack}
            onSubmit={(f) =>
              go("respond_booking", {
                p_accept: true,
                p_acknowledged: ack,
                p_meeting_url: f.url || null,
                p_note: "",
              })
            }
          >
            <Field
              label="Video meeting link"
              hint="You can add this later. Turn off recording and transcripts in the meeting."
            >
              {(p) => (
                <Input {...p} name="url" type="url" placeholder="https://" pattern="https://.*" />
              )}
            </Field>
            <div className="space-y-4 rounded-lg bg-muted p-4">
              <DataRules />
              <Check checked={ack} onChange={setAck}>
                I can solve this within the limits, and I will follow these rules.
              </Check>
            </div>
          </FormBox>
        </Modal>
      );
    case "decline":
      return (
        <Modal
          open
          onClose={onClose}
          title="Decline this session"
          note="The professional's credits are released right away."
        >
          <FormBox
            {...box}
            button="Decline"
            onSubmit={(f) =>
              go("respond_booking", {
                p_accept: false,
                p_acknowledged: false,
                p_meeting_url: null,
                p_note: f.note,
              })
            }
          >
            <Field label="Note for the professional (optional)">
              {(p) => <Textarea {...p} name="note" maxLength={500} rows={3} />}
            </Field>
          </FormBox>
        </Modal>
      );
    case "cancel":
      return (
        <Modal
          open
          onClose={onClose}
          title="Cancel this session?"
          note={
            charge
              ? `The session is less than ${s!.cancel_free_hours} hours away, so ${charge} of ${b.credits} credits will be used.`
              : "All held credits go back to your company."
          }
        >
          <FormBox
            {...box}
            danger
            button="Cancel session"
            onSubmit={(f) => go("cancel_booking", { p_reason: f.reason })}
          >
            <Field label="Reason (optional)">
              {(p) => <Textarea {...p} name="reason" maxLength={500} rows={3} />}
            </Field>
          </FormBox>
        </Modal>
      );
    case "move":
      return (
        <Modal
          open
          onClose={onClose}
          title="Propose a new time"
          note="The session only moves if the other person agrees."
        >
          {teaching ? (
            <FormBox
              {...box}
              button="Propose time"
              onSubmit={(f) => go("propose_reschedule", { p_start: new Date(f.at).toISOString() })}
            >
              <Field label="New start time" hint="In your own time zone.">
                {(p) => <Input {...p} name="at" type="datetime-local" step={1800} required />}
              </Field>
            </FormBox>
          ) : (
            <div className="space-y-5">
              <SlotPicker
                person={b.instructor_id}
                purpose="teaching"
                minutes={minutes(b.starts_at, b.ends_at)}
                value={slot}
                onPick={setSlot}
              />
              <div className="flex justify-end gap-2">
                <Button variant="outline" onClick={onClose}>
                  Back
                </Button>
                <Busy
                  busy={act.isPending}
                  disabled={!slot}
                  onClick={() => go("propose_reschedule", { p_start: slot })}
                >
                  Propose time
                </Busy>
              </div>
            </div>
          )}
        </Modal>
      );
    case "link":
      return (
        <Modal
          open
          onClose={onClose}
          title="Video meeting link"
          note="Use a service your company allows. Turn off recording and transcripts."
        >
          <FormBox
            {...box}
            button="Save link"
            onSubmit={(f) => go("set_meeting_link", { p_url: f.url })}
          >
            <Field label="Link">
              {(p) => (
                <Input
                  {...p}
                  name="url"
                  type="url"
                  pattern="https://.*"
                  placeholder="https://"
                  required
                  defaultValue={b.meeting_url ?? ""}
                />
              )}
            </Field>
          </FormBox>
        </Modal>
      );
    case "stop":
      return (
        <Modal
          open
          onClose={onClose}
          title="Stop the session and report"
          note="Do not repeat the confidential detail itself. LaunchPad will follow up and settle the credits."
        >
          <FormBox
            {...box}
            danger
            button="Stop and report"
            onSubmit={(f) => go("stop_session", { p_kind: f.kind, p_description: f.description })}
          >
            <Field label="What happened?">
              {(p) => (
                <Select {...p} name="kind">
                  <option value="data_disclosure">Confidential information was shared</option>
                  <option value="conduct">Behavior was not acceptable</option>
                  <option value="technical">A technical problem ended the session</option>
                  <option value="other">Something else</option>
                </Select>
              )}
            </Field>
            <Field label="Describe it briefly">
              {(p) => (
                <Textarea
                  {...p}
                  name="description"
                  required
                  minLength={10}
                  maxLength={2000}
                  rows={4}
                />
              )}
            </Field>
          </FormBox>
        </Modal>
      );
    case "dispute":
      return (
        <Modal open onClose={onClose} title="Ask LaunchPad to review this session">
          <FormBox
            {...box}
            button="Send for review"
            onSubmit={(f) => go("dispute_session", { p_reason: f.reason })}
          >
            <Field label="What should we look at?">
              {(p) => (
                <Textarea {...p} name="reason" required minLength={10} maxLength={1000} rows={4} />
              )}
            </Field>
          </FormBox>
        </Modal>
      );
    case "absent":
      return (
        <Modal
          open
          onClose={onClose}
          title={teaching ? "The professional didn't come" : "The student didn't come"}
          note={
            teaching
              ? `${s?.no_show_charge_pct ?? 100}% of the credits are used. They can dispute this.`
              : "LaunchPad will check and return your credits."
          }
        >
          <FormBox
            {...box}
            button="Confirm"
            onSubmit={(f) =>
              go("report_session", {
                p_outcome: teaching ? "no_show_learner" : "no_show_instructor",
                p_note: f.note,
              })
            }
          >
            <Field label="Note (optional)">
              {(p) => <Textarea {...p} name="note" maxLength={500} rows={3} />}
            </Field>
          </FormBox>
        </Modal>
      );
    case "note":
      return (
        <NoteDialog b={b} box={box} save={(note) => go("save_solution_note", { p_note: note })} />
      );
    case "review":
      return (
        <Modal
          open
          onClose={onClose}
          title={teaching ? "Review this session" : "Is your problem solved?"}
          note={
            teaching ? "Only LaunchPad sees this." : "Your company only ever sees group averages."
          }
        >
          <FormBox
            {...box}
            button="Send review"
            onSubmit={(f) =>
              go("submit_review", {
                p_rating: Number(f.rating),
                p_before: f.before ? Number(f.before) : null,
                p_after: f.after ? Number(f.after) : null,
                p_minutes_saved: f.saved ? Number(f.saved) : null,
                p_feedback: f.feedback,
                p_solved: f.solved ?? null,
                p_can_repeat: f.repeat ?? null,
              })
            }
          >
            {!teaching && (
              <>
                <Answer name="solved" label="Is the problem solved?" />
                <Answer name="repeat" label="Could you do this again without the student?" />
                <p className="text-sm text-muted-foreground">
                  Two yeses close the problem. Otherwise you can book a follow-up.
                </p>
              </>
            )}
            <Scale
              name="rating"
              label={
                teaching
                  ? "How satisfied are you with this session?"
                  : "How useful was the session?"
              }
              ends={["not at all", "very"]}
            />
            {!teaching && (
              <>
                <Scale
                  name="before"
                  label="Your confidence with tools like this before"
                  ends={["none", "high"]}
                />
                <Scale name="after" label="Your confidence now" ends={["none", "high"]} />
                <Field
                  label="Minutes a week you expect to save (optional)"
                  hint="Your own estimate."
                >
                  {(p) => <Input {...p} name="saved" type="number" min={0} max={2400} />}
                </Field>
              </>
            )}
            <Field
              label={
                teaching
                  ? "Anything LaunchPad should know?"
                  : "What went well, and what could be better?"
              }
            >
              {(p) => <Textarea {...p} name="feedback" maxLength={1500} rows={3} />}
            </Field>
          </FormBox>
        </Modal>
      );
  }
}

function NoteDialog({
  b,
  box,
  save,
}: {
  b: Booking;
  box: { busy: boolean; onClose: () => void };
  save: (note: Record<string, string>) => void;
}) {
  const q = useNote(b.id);
  return (
    <Modal
      open
      onClose={box.onClose}
      title="Solution note"
      note="The professional keeps this. Use made-up examples only, and leave out names, figures and anything confidential."
    >
      <Load q={q}>
        {(row) => (
          <FormBox {...box} button="Save note" onSubmit={save}>
            {NOTE.map((x) => (
              <Field key={x.key} label={x.optional ? `${x.label} (optional)` : x.label}>
                {(p) => (
                  <Textarea
                    {...p}
                    name={x.key}
                    required={!x.optional}
                    maxLength={1000}
                    rows={x.key === "works" ? 4 : 2}
                    defaultValue={row?.note[x.key]}
                  />
                )}
              </Field>
            ))}
          </FormBox>
        )}
      </Load>
    </Modal>
  );
}
