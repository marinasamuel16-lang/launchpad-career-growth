import { createFileRoute } from "@tanstack/react-router";
import { useMemo, useState } from "react";
import { db } from "@/integrations/supabase/client";
import { rows, rpc, useAction, useMe, useRows, useRpc, type Me, type Person } from "@/lib/api";
import { list, when } from "@/lib/format";
import { Availability } from "@/components/availability";
import { FormBox, FormModal } from "@/components/forms";
import { ReportDialog } from "@/components/incident";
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
  Tabs,
  Tags,
} from "@/components/kit";
import { FUNCTIONS, INDUSTRIES, LEADERSHIP } from "@/components/profile-form";
import { SlotPicker } from "@/components/slots";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";

export const Route = createFileRoute("/_member/app/mentoring")({ component: Mentoring });
function Mentoring() {
  const { data: me } = useMe();
  return me!.kind === "eic" ? <Student me={me!} /> : <Mentor me={me!} />;
}
type Talk = {
  id: string;
  mentee_id: string;
  mentor_id: string;
  topic: string;
  message: string;
  starts_at: string;
  status: string;
  meeting_url: string | null;
  response_note: string;
  mentee_rating: number | null;
  mentee: Person | null;
  mentor: Person | null;
};
const useTalks = (me: string) =>
  useRows<Talk[]>(["talks", me], () =>
    db()
      .from("mentorship_requests")
      .select(
        "*, mentee:profiles!mentorship_requests_mentee_id_fkey(id,full_name,headline,timezone), mentor:profiles!mentorship_requests_mentor_id_fkey(id,full_name,headline,timezone)",
      )
      .or(`mentor_id.eq.${me},mentee_id.eq.${me}`)
      .order("starts_at", { ascending: false }),
  );

function Mentor({ me }: { me: Me }) {
  const q = useRows<{ mentoring_enabled: boolean; mentoring_topics: string[] } | null>(
    ["mentoring", me.id],
    () =>
      db()
        .from("professional_profiles")
        .select("mentoring_enabled,mentoring_topics")
        .eq("user_id", me.id)
        .maybeSingle(),
  );
  const save = useAction(
    (a: { on: boolean; topics: string[] }) =>
      rpc("set_mentoring", { p_enabled: a.on, p_topics: a.topics }),
    "Saved.",
  );
  return (
    <Page
      title="Mentoring"
      intro="Offer voluntary 30-minute career conversations to students and early-career people. It is separate from your sessions and never required."
    >
      <Load q={q}>
        {(p) => {
          const on = !!p?.mentoring_enabled,
            topics = p?.mentoring_topics ?? [];
          return (
            <>
              <Panel
                title={on ? "You are open to conversations" : "You are not listed as a mentor"}
                note={
                  on
                    ? "Students can see your profile and ask for a time."
                    : "Nobody can request a conversation until you turn this on."
                }
                action={
                  <Busy
                    variant={on ? "outline" : "default"}
                    busy={save.isPending}
                    onClick={() => save.mutate({ on: !on, topics })}
                  >
                    {on ? "Stop offering" : "Offer conversations"}
                  </Busy>
                }
              >
                {on && (
                  <form
                    key={topics.join()}
                    className="flex flex-wrap items-end gap-3"
                    onSubmit={(e) => {
                      e.preventDefault();
                      save.mutate({
                        on,
                        topics: list(String(new FormData(e.currentTarget).get("topics"))),
                      });
                    }}
                  >
                    <Field
                      label="Topics you are happy to discuss"
                      hint="Separate with commas."
                      className="min-w-0 flex-1 basis-72"
                    >
                      {(x) => (
                        <Input
                          {...x}
                          name="topics"
                          defaultValue={topics.join(", ")}
                          placeholder="Career paths, interviewing, leadership"
                          maxLength={400}
                        />
                      )}
                    </Field>
                    <Busy
                      type="submit"
                      variant="outline"
                      busy={save.isPending}
                      className="mb-[1.35rem]"
                    >
                      Save topics
                    </Busy>
                  </form>
                )}
              </Panel>
              {on && <Availability me={me.id} purpose="mentoring" />}
            </>
          );
        }}
      </Load>
      <Talks me={me} />
    </Page>
  );
}
function Student({ me }: { me: Me }) {
  const [tab, setTab] = useState<"find" | "mine">("find");
  return (
    <Page
      title="Career conversations"
      intro="Ask an experienced professional for 30 minutes on careers, leadership, interviewing or their industry. Separate from teaching, and always voluntary for them."
    >
      <Tabs
        value={tab}
        onChange={setTab}
        items={[
          ["find", "Find someone"],
          ["mine", "Your requests"],
        ]}
      />
      {tab === "find" ? <Directory /> : <Talks me={me} />}
    </Page>
  );
}
type Pro = {
  user_id: string;
  full_name: string;
  headline: string;
  bio: string;
  job_title: string;
  industry: string;
  job_function: string;
  education: string;
  leadership: string;
  expertise: string[];
  can_teach: string[];
  wants_to_learn: string[];
  topics: string[];
  has_times: boolean;
};
function Directory() {
  const q = useRpc<Pro[]>("mentor_directory");
  const none = {
    text: "",
    industry: "",
    job_function: "",
    leadership: "",
    education: "",
    open: false,
  };
  const [f, setF] = useState(none);
  const [ask, setAsk] = useState<Pro | null>(null);
  const found = useMemo(
    () =>
      (q.data ?? []).filter((p) => {
        const all = [
          p.full_name,
          p.headline,
          p.bio,
          p.job_title,
          p.industry,
          p.job_function,
          ...p.expertise,
          ...p.can_teach,
          ...p.wants_to_learn,
          ...p.topics,
        ]
          .join(" ")
          .toLowerCase();
        return (
          f.text
            .toLowerCase()
            .split(/\s+/)
            .every((w) => all.includes(w)) &&
          (!f.industry || p.industry === f.industry) &&
          (!f.job_function || p.job_function === f.job_function) &&
          (!f.leadership || p.leadership === f.leadership) &&
          p.education.toLowerCase().includes(f.education.trim().toLowerCase()) &&
          (!f.open || p.has_times)
        );
      }),
    [q.data, f],
  );
  const pick = (
    k: "industry" | "job_function" | "leadership",
    text: string,
    opts: readonly string[],
  ) => (
    <Field label={text}>
      {(p) => (
        <Select {...p} value={f[k]} onChange={(e) => setF({ ...f, [k]: e.target.value })}>
          <option value="">Any</option>
          {opts.map((o) => (
            <option key={o}>{o}</option>
          ))}
        </Select>
      )}
    </Field>
  );
  return (
    <>
      <Panel>
        <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
          <Field label="Career interest or expertise">
            {(p) => (
              <Input
                {...p}
                type="search"
                value={f.text}
                onChange={(e) => setF({ ...f, text: e.target.value })}
                placeholder="Supply chain, interviewing…"
              />
            )}
          </Field>
          {pick("industry", "Industry", INDUSTRIES)}
          {pick("job_function", "Job function", FUNCTIONS)}
          {pick("leadership", "Leadership experience", LEADERSHIP)}
          <Field label="Educational background">
            {(p) => (
              <Input
                {...p}
                value={f.education}
                onChange={(e) => setF({ ...f, education: e.target.value })}
                placeholder="School or degree"
              />
            )}
          </Field>
          <div className="self-center pt-5">
            <Check checked={f.open} onChange={(open) => setF({ ...f, open })}>
              Has open times
            </Check>
          </div>
        </div>
      </Panel>
      <Load q={q}>
        {(all) =>
          found.length === 0 ? (
            <Empty
              title={
                all.length
                  ? "Nobody matches these filters"
                  : "No professionals are offering conversations yet"
              }
              action={
                all.length ? (
                  <Button variant="outline" onClick={() => setF(none)}>
                    Clear filters
                  </Button>
                ) : undefined
              }
            />
          ) : (
            <ul className="grid gap-5 lg:grid-cols-2">
              {found.map((p) => (
                <li key={p.user_id} className="flex flex-col rounded-xl border bg-card p-6">
                  <h2 className="text-lg font-semibold">{p.full_name}</h2>
                  <p className="text-sm text-muted-foreground">
                    {[p.job_title, p.industry].filter(Boolean).join(", ")}
                  </p>
                  {p.bio && <p className="mt-3">{p.bio}</p>}
                  <div className="my-5 space-y-4 text-sm">
                    {(
                      [
                        ["What I can teach", p.can_teach.length ? p.can_teach : p.expertise],
                        ["What I want to learn", p.wants_to_learn],
                        ["Happy to talk about", p.topics],
                      ] as const
                    )
                      .filter(([, v]) => v.length)
                      .map(([k, v]) => (
                        <div key={k}>
                          <p className="mb-1.5 text-muted-foreground">{k}</p>
                          <Tags items={v} />
                        </div>
                      ))}
                    {(p.leadership || p.education) && (
                      <p className="text-muted-foreground">
                        {[p.leadership, p.education].filter(Boolean).join(". ")}
                      </p>
                    )}
                  </div>
                  {p.has_times ? (
                    <Button className="mt-auto self-start" onClick={() => setAsk(p)}>
                      Ask for a conversation<span className="sr-only"> with {p.full_name}</span>
                    </Button>
                  ) : (
                    <p className="mt-auto text-sm text-muted-foreground">No open times right now</p>
                  )}
                </li>
              ))}
            </ul>
          )
        }
      </Load>
      {ask && <Ask p={ask} onClose={() => setAsk(null)} />}
    </>
  );
}
function Ask({ p, onClose }: { p: Pro; onClose: () => void }) {
  const [slot, setSlot] = useState<string | null>(null);
  const [ack, setAck] = useState(false);
  const send = useAction(
    (f: Record<string, string>) =>
      rpc("request_conversation", {
        p_mentor: p.user_id,
        p_topic: f.topic,
        p_message: f.message,
        p_start: slot,
        p_acknowledged: ack,
      }),
    "Request sent.",
    onClose,
  );
  return (
    <Modal
      open
      onClose={onClose}
      title={`Ask ${p.full_name} for 30 minutes`}
      note="They can accept or decline. No payment or credits are involved."
    >
      <FormBox
        onSubmit={(f) => send.mutate(f)}
        busy={send.isPending}
        disabled={!slot || !ack}
        button="Send request"
        onClose={onClose}
      >
        <Field label="What would you like to talk about?">
          {(x) => (
            <Input {...x} name="topic" required minLength={3} maxLength={160} list="topics" />
          )}
        </Field>
        <datalist id="topics">
          {p.topics.map((t) => (
            <option key={t} value={t} />
          ))}
        </datalist>
        <Field label="A short introduction">
          {(x) => <Textarea {...x} name="message" maxLength={1000} rows={3} />}
        </Field>
        <SlotPicker
          person={p.user_id}
          purpose="mentoring"
          minutes={30}
          value={slot}
          onPick={setSlot}
        />
        <div className="space-y-4 rounded-lg bg-muted p-4">
          <DataRules />
          <Check checked={ack} onChange={setAck}>
            I will follow these rules and be respectful of their time.
          </Check>
        </div>
      </FormBox>
    </Modal>
  );
}
function Talks({ me }: { me: Me }) {
  const q = useTalks(me.id);
  const [open, setOpen] = useState<{
    t: Talk;
    kind: "accept" | "decline" | "cancel" | "rate" | "report" | "block";
  } | null>(null);
  const done = useAction(
    (id: string) => rpc("update_conversation", { p_request: id, p_action: "complete" }),
    "Marked as completed.",
  );
  return (
    <section>
      <h2 className="mb-3 text-lg font-semibold">Conversations</h2>
      <Load q={q}>
        {(ts) =>
          ts.length === 0 ? (
            <Empty title="No conversations yet">
              {me.kind === "eic"
                ? "Requests you send will appear here."
                : "Requests from students will appear here."}
            </Empty>
          ) : (
            <ul className="space-y-4">
              {ts.map((t) => {
                const mentor = t.mentor_id === me.id,
                  other = mentor ? t.mentee : t.mentor,
                  past = Date.parse(t.starts_at) <= Date.now();
                return (
                  <li key={t.id}>
                    <Panel
                      title={t.topic}
                      note={`With ${other?.full_name ?? "a member"}${other?.headline ? `, ${other.headline}` : ""}`}
                      action={
                        <Status s={t.status}>
                          {t.status === "requested"
                            ? past
                              ? "Expired"
                              : mentor
                                ? "Needs your answer"
                                : "Waiting for an answer"
                            : undefined}
                        </Status>
                      }
                    >
                      <Facts
                        items={[
                          ["When", when(t.starts_at)],
                          [
                            "Meeting link",
                            t.status === "accepted" ? (
                              t.meeting_url ? (
                                <a
                                  className="text-primary underline"
                                  target="_blank"
                                  rel="noreferrer noopener"
                                  href={t.meeting_url}
                                >
                                  Open the meeting
                                </a>
                              ) : (
                                "Not added yet"
                              )
                            ) : null,
                          ],
                          ["Introduction", t.message || null],
                          ["Note", t.response_note || null],
                        ]}
                      />
                      <div className="mt-5 flex flex-wrap gap-2">
                        {mentor && t.status === "requested" && !past && (
                          <>
                            <Button onClick={() => setOpen({ t, kind: "accept" })}>Accept</Button>
                            <Button
                              variant="outline"
                              onClick={() => setOpen({ t, kind: "decline" })}
                            >
                              Decline
                            </Button>
                          </>
                        )}
                        {t.status === "accepted" &&
                          past &&
                          (mentor ? (
                            <Busy busy={done.isPending} onClick={() => done.mutate(t.id)}>
                              We talked
                            </Busy>
                          ) : (
                            <Button onClick={() => setOpen({ t, kind: "rate" })}>We talked</Button>
                          ))}
                        {((t.status === "requested" && !mentor) || t.status === "accepted") &&
                          !past && (
                            <Button
                              variant="outline"
                              onClick={() => setOpen({ t, kind: "cancel" })}
                            >
                              Cancel
                            </Button>
                          )}
                        <Button variant="ghost" onClick={() => setOpen({ t, kind: "report" })}>
                          Report
                        </Button>
                        <Button variant="ghost" onClick={() => setOpen({ t, kind: "block" })}>
                          Block
                        </Button>
                      </div>
                    </Panel>
                  </li>
                );
              })}
            </ul>
          )
        }
      </Load>
      {open && (
        <TalkDialog
          {...open}
          other={open.t.mentor_id === me.id ? open.t.mentee_id : open.t.mentor_id}
          onClose={() => setOpen(null)}
        />
      )}
    </section>
  );
}
function TalkDialog({
  t,
  kind,
  other,
  onClose,
}: {
  t: Talk;
  kind: "accept" | "decline" | "cancel" | "rate" | "report" | "block";
  other: string;
  onClose: () => void;
}) {
  const go = (p_action: string, x: Record<string, unknown> = {}) =>
    rpc("update_conversation", { p_request: t.id, p_action, ...x });
  const note = (
    <Field label="Note (optional)">
      {(p) => <Textarea {...p} name="note" rows={3} maxLength={500} />}
    </Field>
  );
  if (kind === "report") return <ReportDialog mentorship={t.id} onClose={onClose} />;
  if (kind === "block")
    return (
      <FormModal
        title="Block this person?"
        note="They won't be able to find you, book you or contact you. They are not told. You can undo this in your profile."
        button="Block"
        danger
        done="Blocked."
        onClose={onClose}
        run={() =>
          rows(
            db()
              .from("user_blocks")
              .insert({
                blocked_id: other,
                blocker_id: t.mentor_id === other ? t.mentee_id : t.mentor_id,
              }),
          )
        }
      />
    );
  if (kind === "accept")
    return (
      <FormModal
        title="Accept this conversation"
        note={when(t.starts_at)}
        button="Accept"
        done="Accepted."
        onClose={onClose}
        run={(f) => go("accept", { p_note: f.note, p_meeting_url: f.url || null })}
      >
        <Field label="Video meeting link">
          {(p) => (
            <Input
              {...p}
              name="url"
              type="url"
              pattern="https://.*"
              placeholder="https://"
              required
            />
          )}
        </Field>
        {note}
      </FormModal>
    );
  if (kind === "rate")
    return (
      <FormModal
        title="How was the conversation?"
        note="Only LaunchPad sees your answer."
        button="Save"
        onClose={onClose}
        run={(f) => go("complete", { p_rating: Number(f.rating) })}
      >
        <Field label="Rating">
          {(p) => (
            <Select {...p} name="rating" defaultValue="5">
              {[5, 4, 3, 2, 1].map((n) => (
                <option key={n} value={n}>
                  {n} of 5
                </option>
              ))}
            </Select>
          )}
        </Field>
      </FormModal>
    );
  return (
    <FormModal
      title={kind === "decline" ? "Decline this request" : "Cancel this conversation?"}
      button={kind === "decline" ? "Decline" : "Cancel conversation"}
      danger={kind === "cancel"}
      done="Done."
      onClose={onClose}
      run={(f) => go(kind, { p_note: f.note })}
    >
      {note}
    </FormModal>
  );
}
