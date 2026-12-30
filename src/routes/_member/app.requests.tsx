import { createFileRoute, Link } from "@tanstack/react-router";
import { useState, type FormEvent } from "react";
import { db } from "@/integrations/supabase/client";
import { rpc, useAction, useMe, useRows } from "@/lib/api";
import { date, label } from "@/lib/format";
import { BookingForm } from "@/components/booking";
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
} from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";

export type CustomRequest = {
  id: string;
  user_id: string;
  skill: string;
  software: string;
  level: string;
  process: string;
  outcome: string;
  status: string;
  instructor_id: string | null;
  credits: number | null;
  review_note: string;
  created_at: string;
};
export const Route = createFileRoute("/_member/app/requests")({ component: Requests });
function Requests() {
  const { data: me } = useMe();
  const [adding, setAdding] = useState(false);
  const [booking, setBooking] = useState<CustomRequest | null>(null);
  const q = useRows<CustomRequest[]>(["custom_requests", me!.id], () =>
    db()
      .from("custom_requests")
      .select("*")
      .or(`user_id.eq.${me!.id},instructor_id.eq.${me!.id}`)
      .order("created_at", { ascending: false }),
  );
  const eic = me!.kind === "eic",
    canAsk = !eic && me!.org?.status === "approved";
  if (booking)
    return (
      <Page
        title={booking.skill}
        intro="Book your matched instructor."
        action={
          <Button variant="outline" onClick={() => setBooking(null)}>
            Back to requests
          </Button>
        }
      >
        <BookingForm
          target={{
            title: booking.skill,
            credits: booking.credits!,
            minutes: booking.credits! * 30,
            software: [booking.software],
            request: {
              id: booking.id,
              instructor: booking.instructor_id!,
              software: booking.software,
              level: booking.level,
              objective: booking.outcome,
            },
          }}
        />
      </Page>
    );
  return (
    <Page
      title="Custom requests"
      intro={
        eic
          ? "Requests LaunchPad has matched with you. The learner picks a time from your availability."
          : "Ask to learn a digital skill that isn't in the catalog. We review it and match you with an instructor."
      }
      action={canAsk && <Button onClick={() => setAdding(true)}>New request</Button>}
    >
      <Load q={q}>
        {(rs) =>
          rs.length === 0 ? (
            <Empty
              title="No custom requests yet"
              action={
                !eic && !me!.org ? (
                  <Button asChild>
                    <Link to="/app/company">Join a workspace first</Link>
                  </Button>
                ) : undefined
              }
            >
              {eic
                ? "LaunchPad will notify you when a request suits your skills."
                : "Requests are about learning to do a task yourself, not having someone do it for you."}
            </Empty>
          ) : (
            <ul className="space-y-4">
              {rs.map((r) => (
                <li key={r.id}>
                  <Panel
                    title={r.skill}
                    note={`${r.software}, ${label(r.level).toLowerCase()}. Sent ${date(r.created_at)}.`}
                    action={<Status s={r.status} />}
                  >
                    <dl className="grid gap-4 text-sm sm:grid-cols-2">
                      <div>
                        <dt className="text-muted-foreground">Process to improve</dt>
                        <dd className="mt-0.5">{r.process}</dd>
                      </div>
                      <div>
                        <dt className="text-muted-foreground">Goal</dt>
                        <dd className="mt-0.5">{r.outcome}</dd>
                      </div>
                    </dl>
                    {r.review_note && (
                      <p className="mt-4 rounded-lg bg-muted p-3 text-sm">
                        LaunchPad: {r.review_note}
                      </p>
                    )}
                    {r.status === "approved" && r.user_id === me!.id && (
                      <Button className="mt-5" onClick={() => setBooking(r)}>
                        Book for {r.credits} credits
                      </Button>
                    )}
                  </Panel>
                </li>
              ))}
            </ul>
          )
        }
      </Load>
      {adding && (
        <NewRequest software={me!.org?.approved_software ?? []} onClose={() => setAdding(false)} />
      )}
    </Page>
  );
}
function NewRequest({ software, onClose }: { software: string[]; onClose: () => void }) {
  const [clean, setClean] = useState(false);
  const send = useAction(
    (f: Record<string, string>) =>
      rpc("submit_custom_request", {
        p_skill: f.skill,
        p_software: f.software,
        p_level: f.level,
        p_process: f.process,
        p_outcome: f.outcome,
        p_no_confidential: clean,
      }),
    "Request sent. We will review it.",
    onClose,
  );
  return (
    <Modal
      open
      onClose={onClose}
      title="Request a skill"
      note="Describe the task in general terms. No customer names, internal documents or confidential details."
    >
      <form
        className="space-y-5"
        onSubmit={(e: FormEvent<HTMLFormElement>) => {
          e.preventDefault();
          send.mutate(Object.fromEntries(new FormData(e.currentTarget)) as Record<string, string>);
        }}
      >
        <Field label="What skill would you like to learn?">
          {(p) => <Input {...p} name="skill" required minLength={3} maxLength={200} />}
        </Field>
        <Field label="What software is approved by your employer?">
          {(p) => (
            <>
              <Input
                {...p}
                name="software"
                required
                minLength={2}
                maxLength={200}
                list="approved"
              />
              <datalist id="approved">
                {software.map((s) => (
                  <option key={s} value={s} />
                ))}
              </datalist>
            </>
          )}
        </Field>
        <Field label="What is your current experience level?">
          {(p) => (
            <Select {...p} name="level">
              <option value="beginner">Beginner</option>
              <option value="intermediate">Intermediate</option>
              <option value="advanced">Advanced</option>
            </Select>
          )}
        </Field>
        <Field
          label="What repetitive process are you trying to improve?"
          hint="For example: combining weekly lists from several teams."
        >
          {(p) => (
            <Textarea {...p} name="process" required minLength={10} maxLength={1500} rows={3} />
          )}
        </Field>
        <Field label="What would you like to be able to do independently after the session?">
          {(p) => (
            <Textarea {...p} name="outcome" required minLength={10} maxLength={1500} rows={3} />
          )}
        </Field>
        <Check checked={clean} onChange={setClean}>
          My request has no confidential information, company documents or customer names.
        </Check>
        <div className="flex justify-end gap-2">
          <Button type="button" variant="outline" onClick={onClose}>
            Cancel
          </Button>
          <Busy type="submit" busy={send.isPending} disabled={!clean}>
            Send request
          </Busy>
        </div>
      </form>
    </Modal>
  );
}
