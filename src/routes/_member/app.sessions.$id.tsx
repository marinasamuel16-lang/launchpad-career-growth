import { createFileRoute, Link } from "@tanstack/react-router";
import { useState, type ReactNode } from "react";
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
import { AssessmentRow, Materials, useAttempts, type Assessment } from "@/components/curriculum";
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
};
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
  | "score"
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
    "Session recorded. The learner will be asked for a review.",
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
      intro={`${learning ? "Taught by" : "Learner:"} ${other?.full_name ?? "a member"}`}
      action={<SessionStatus b={b} me={me.id} />}
    >
      {b.status === "requested" && teaching && (
        <Callout
          title="Can you teach this session?"
          text={`${when(b.starts_at)}, ${minutes(b.starts_at, b.ends_at)} minutes.`}
        >
          <Button onClick={() => setDialog("accept")}>Accept</Button>
          <Button variant="outline" onClick={() => setDialog("decline")}>
            Decline
          </Button>
        </Callout>
      )}
      {b.status === "requested" && learning && (
        <Callout
          title="Waiting for your instructor"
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
          text="Record what happened so the credits and your pay can be settled."
        >
          <Busy busy={delivered.isPending} onClick={() => delivered.mutate()}>
            We completed the session
          </Busy>
          <Button variant="outline" onClick={() => setDialog("absent")}>
            The learner didn't come
          </Button>
        </Callout>
      )}
      {b.status === "confirmed" && reportable && learning && (
        <Callout
          title="Did the session take place?"
          text="Your instructor records completion. If they didn't come, tell us."
        >
          <Button variant="outline" onClick={() => setDialog("absent")}>
            My instructor didn't come
          </Button>
        </Callout>
      )}
      {b.status === "delivered" && learning && !mine && (
        <Callout
          title="Finish up"
          text={`Take the knowledge check below, then leave a review.${s ? ` The session closes by itself after ${s.auto_complete_hours} hours.` : ""}`}
        >
          <Button onClick={() => setDialog("review")}>Leave a review</Button>
        </Callout>
      )}
      {["delivered", "completed"].includes(b.status) &&
        !mine &&
        (teaching || b.status === "completed") && (
          <Callout
            title={teaching ? "How was teaching this session?" : "Share your review"}
            text={
              teaching
                ? "Only LaunchPad sees your answer."
                : "Your instructor will see your rating and feedback."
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
              teaching ? "Learner" : "Instructor",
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
            ["Software", b.software],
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
            ["Task or problem to solve", b.objective || null],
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
      {b.version_id && !["requested", "declined", "expired", "cancelled"].includes(b.status) && (
        <Learning
          b={b}
          learning={learning}
          teaching={teaching}
          onScore={() => setDialog("score")}
        />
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
function Learning({
  b,
  learning,
  teaching,
  onScore,
}: {
  b: Booking;
  learning: boolean;
  teaching: boolean;
  onScore: () => void;
}) {
  const done = ["delivered", "completed", "disputed"].includes(b.status);
  const as = useRows<Assessment[]>(["assessments", b.version_id, b.status], () =>
    db()
      .from("assessments")
      .select("*")
      .eq("version_id", b.version_id)
      .neq("kind", "qualification"),
  );
  const attempts = useAttempts(b.id);
  const score = useRows<{ score: number; max_score: number; passed: boolean; note: string }[]>(
    ["practical", b.id],
    () => db().from("practical_reviews").select("*").eq("booking_id", b.id),
  );
  const about = {
    pre: "Before the session. Helps your instructor pitch it right.",
    post: "After the session. Needed before you review.",
    practical: "After the session. Shows you can do it alone.",
    qualification: "",
  };
  const order = ["pre", "post", "practical"];
  return (
    <>
      {learning && (
        <section>
          <h2 className="mb-3 text-lg font-semibold">Skills checks</h2>
          <Load q={as}>
            {(list) =>
              list.length === 0 ? (
                <Empty title="No skills checks for this session yet" />
              ) : (
                <ul className="divide-y rounded-xl border bg-card">
                  {list
                    .sort((x, y) => order.indexOf(x.kind) - order.indexOf(y.kind))
                    .map((a) => (
                      <AssessmentRow
                        key={a.id}
                        a={a}
                        booking={b.id}
                        attempts={attempts.data ?? []}
                        about={about[a.kind]}
                      />
                    ))}
                </ul>
              )
            }
          </Load>
          {!done && (
            <p className="mt-2 text-sm text-muted-foreground">
              The knowledge check and practical test open after the session.
            </p>
          )}
        </section>
      )}
      {(score.data?.[0] || (teaching && done)) && (
        <Panel
          title="Practical test, marked by a person"
          note="Covers the learner's own prompt, corrected draft and template. Only the score is stored."
          action={
            teaching &&
            done && (
              <Button size="sm" variant="outline" onClick={onScore}>
                {score.data?.[0] ? "Change score" : "Record score"}
              </Button>
            )
          }
        >
          {score.data?.[0] ? (
            <p className="font-medium">
              {score.data[0].score} of {score.data[0].max_score},{" "}
              {score.data[0].passed ? "passed" : "not passed yet"}
              {score.data[0].note && (
                <span className="block font-normal text-muted-foreground">
                  {score.data[0].note}
                </span>
              )}
            </p>
          ) : (
            <p className="text-muted-foreground">Not marked yet.</p>
          )}
        </Panel>
      )}
      <section>
        <h2 className="mb-3 text-lg font-semibold">
          {teaching ? "Prep kit and practice files" : "Take-home materials"}
        </h2>
        <Materials
          version={b.version_id!}
          emptyText="Materials appear here once the curriculum is published."
        />
      </section>
    </>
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
                I will follow these rules in this session.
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
          note="The learner's credits are released right away."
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
            <Field label="Note for the learner (optional)">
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
          title={teaching ? "The learner didn't come" : "Your instructor didn't come"}
          note={
            teaching
              ? `${s?.no_show_charge_pct ?? 100}% of the credits are used. The learner can dispute this.`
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
    case "score":
      return (
        <Modal
          open
          onClose={onClose}
          title="Record the practical score"
          note="Use the marking guide in the lesson materials. Do not paste the learner's work here."
        >
          <FormBox
            {...box}
            button="Save score"
            onSubmit={(f) =>
              go("record_practical_score", {
                p_score: Number(f.score),
                p_max: Number(f.max),
                p_passed: f.passed === "yes",
                p_note: f.note,
              })
            }
          >
            <div className="grid grid-cols-2 gap-4">
              <Field label="Score">
                {(p) => <Input {...p} name="score" type="number" min={0} max={100} required />}
              </Field>
              <Field label="Out of">
                {(p) => (
                  <Input
                    {...p}
                    name="max"
                    type="number"
                    min={1}
                    max={100}
                    defaultValue={20}
                    required
                  />
                )}
              </Field>
            </div>
            <Field label="Result">
              {(p) => (
                <Select {...p} name="passed">
                  <option value="yes">Passed</option>
                  <option value="no">Not passed yet</option>
                </Select>
              )}
            </Field>
            <Field label="Feedback for the learner">
              {(p) => <Textarea {...p} name="note" maxLength={1000} rows={3} />}
            </Field>
          </FormBox>
        </Modal>
      );
    case "review":
      return (
        <Modal
          open
          onClose={onClose}
          title={teaching ? "Review this session" : "Review your session"}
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
              })
            }
          >
            <Scale
              name="rating"
              label={
                teaching
                  ? "How satisfied are you with teaching this session?"
                  : "How useful was the session?"
              }
              ends={["not at all", "very"]}
            />
            {!teaching && (
              <>
                <Scale
                  name="before"
                  label="Your confidence with this skill before"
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
