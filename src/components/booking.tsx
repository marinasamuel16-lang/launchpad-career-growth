import { Link, useNavigate } from "@tanstack/react-router";
import { useRef, useState } from "react";
import { db } from "@/integrations/supabase/client";
import { rpc, useAction, useMe, useRows, useRpc, useSettings } from "@/lib/api";
import { plural, when } from "@/lib/format";
import { Busy, Check, DataRules, Empty, Facts, Field, Load, Panel, Select } from "@/components/kit";
import { Projects, type Project } from "@/components/showcase";
import { SlotPicker } from "@/components/slots";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/textarea";
import { cn } from "@/lib/utils";

type Instructor = {
  user_id: string;
  full_name: string;
  headline: string;
  bio: string;
  university: string | null;
  major: string | null;
  graduation_year: number | null;
  rating: number | null;
  reviews: number;
  sessions: number;
  session_title: string | null;
  approach: string | null;
  projects: Project[];
};
export type Target = {
  title: string;
  credits: number;
  minutes: number;
  software: string[];
  module?: string;
  request?: { id: string; instructor: string; software: string; level: string; objective: string };
};

export function BookingForm({ target: t }: { target: Target }) {
  const { data: me } = useMe();
  const { data: rules } = useSettings();
  const org = me?.org;
  const acct = useRows<{ available: number }[]>(
    ["credit_accounts", org?.id],
    () => db().from("credit_accounts").select("available").eq("org_id", org!.id),
    !!org,
  );
  const people = useRpc<Instructor[]>("module_instructors", { p_module: t.module }, !!t.module);
  const [who, setWho] = useState(t.request?.instructor ?? "");
  const [software, setSoftware] = useState(t.request?.software ?? "");
  const [level, setLevel] = useState(t.request?.level ?? "beginner");
  const [objective, setObjective] = useState(t.request?.objective ?? "");
  const [slot, setSlot] = useState<string | null>(null);
  const [ack, setAck] = useState(false);
  const key = useRef(crypto.randomUUID());
  const navigate = useNavigate();
  const book = useAction(
    () =>
      rpc<string>("create_booking", {
        p_module: t.module ?? null,
        p_custom_request: t.request?.id ?? null,
        p_instructor: who,
        p_start: slot,
        p_software: software,
        p_level: level,
        p_objective: objective,
        p_acknowledged: ack,
        p_client_key: key.current,
      }),
    "Request sent. Your credits are held until the instructor answers.",
    (id) => navigate({ to: "/app/sessions/$id", params: { id: id as string } }),
  );

  if (!org)
    return (
      <Empty
        title="Booking needs a company workspace"
        action={
          <Button asChild>
            <Link to="/app/company">Set up or join a workspace</Link>
          </Button>
        }
      >
        Sessions are paid for with company credits.
      </Empty>
    );
  if (org.status !== "approved")
    return (
      <Empty title="Your workspace is waiting for approval">
        You can book once LaunchPad approves {org.name}.
      </Empty>
    );
  const available = acct.data?.[0]?.available ?? 0;
  if (acct.data && available < t.credits)
    return (
      <Empty title="Your company doesn't have enough credits">
        This session needs {t.credits} and {available} {available === 1 ? "is" : "are"} available.{" "}
        {org.role === "admin"
          ? "Request a package from your company page."
          : "Ask your company administrator to add more."}
      </Empty>
    );
  // Offer the company's approved tools that suit this module, then the rest of the company's list.
  const both = t.software.filter((s) =>
    org.approved_software.some(
      (o) => o.toLowerCase().includes(s.toLowerCase()) || s.toLowerCase().includes(o.toLowerCase()),
    ),
  );
  const tools = [
    ...new Set(
      both.length ? both : org.approved_software.length ? org.approved_software : t.software,
    ),
  ];
  return (
    <div className="space-y-6">
      {!t.request && (
        <Panel
          title="1. Choose your instructor"
          note="Everyone covers the same objectives. Each instructor gets you there with their own work and way of teaching."
        >
          <Load q={people}>
            {(ps) =>
              ps.length === 0 ? (
                <Empty title="No instructors are open for this module yet">
                  New instructors are being reviewed. Please check back soon.
                </Empty>
              ) : (
                <div className="grid gap-3 md:grid-cols-2">
                  {ps.map((p) => (
                    <div
                      key={p.user_id}
                      className={cn(
                        "rounded-lg border hover:border-primary has-[input:focus-visible]:outline-3 has-[input:focus-visible]:outline-ring",
                        who === p.user_id && "border-primary bg-accent",
                      )}
                    >
                      <label className="flex cursor-pointer gap-3 p-4">
                        <input
                          type="radio"
                          name="instructor"
                          className="mt-1 size-4 shrink-0 accent-primary"
                          checked={who === p.user_id}
                          onChange={() => {
                            setWho(p.user_id);
                            setSlot(null);
                          }}
                        />
                        <span className="min-w-0">
                          <span className="block font-semibold">{p.full_name}</span>
                          <span className="block text-sm text-muted-foreground">
                            {[p.major, p.university].filter(Boolean).join(", ")}
                          </span>
                          {p.session_title && (
                            <span className="mt-2 block font-medium">{p.session_title}</span>
                          )}
                          {(p.approach || p.bio) && (
                            <span className="mt-1 block text-sm">{p.approach || p.bio}</span>
                          )}
                          <span className="tnum mt-2 block text-sm text-muted-foreground">
                            {p.reviews > 0
                              ? `Rated ${p.rating} of 5 by ${plural(p.reviews, "learner")}`
                              : "New on Exchange"}
                          </span>
                        </span>
                      </label>
                      {p.projects.length > 0 && (
                        <details className="border-t px-4 py-3">
                          <summary className="cursor-pointer text-sm font-medium text-primary">
                            See {p.full_name.split(" ")[0]}'s projects
                          </summary>
                          <div className="mt-3">
                            <Projects items={p.projects} />
                          </div>
                        </details>
                      )}
                    </div>
                  ))}
                </div>
              )
            }
          </Load>
        </Panel>
      )}
      <Panel title={t.request ? "1. Confirm your setup" : "2. Tell them about you"}>
        <div className="grid gap-5 sm:grid-cols-2">
          <Field label="Software you will practice in" hint="Use what your company has approved.">
            {(p) => (
              <Select {...p} value={software} onChange={(e) => setSoftware(e.target.value)}>
                <option value="">Choose one</option>
                {[...new Set([...(t.request ? [t.request.software] : []), ...tools])].map((s) => (
                  <option key={s}>{s}</option>
                ))}
              </Select>
            )}
          </Field>
          <Field label="Your level">
            {(p) => (
              <Select {...p} value={level} onChange={(e) => setLevel(e.target.value)}>
                <option value="beginner">Beginner</option>
                <option value="intermediate">Intermediate</option>
                <option value="advanced">Advanced</option>
              </Select>
            )}
          </Field>
          <Field
            label="What do you want to be able to do afterwards?"
            hint="Describe a task like yours in general terms, so your instructor can plan around it. No company data, names, customers or confidential details."
            className="sm:col-span-2"
          >
            {(p) => (
              <Textarea
                {...p}
                rows={3}
                maxLength={1000}
                value={objective}
                onChange={(e) => setObjective(e.target.value)}
              />
            )}
          </Field>
        </div>
      </Panel>
      <Panel title={t.request ? "2. Pick a time" : "3. Pick a time"}>
        {who ? (
          <SlotPicker
            person={who}
            purpose="teaching"
            minutes={t.minutes}
            value={slot}
            onPick={setSlot}
          />
        ) : (
          <p className="text-muted-foreground">Choose an instructor to see open times.</p>
        )}
      </Panel>
      <Panel title={t.request ? "3. Confirm" : "4. Confirm"}>
        <Facts
          items={[
            ["Session", t.title],
            ["Time", slot ? when(slot) : "Not chosen yet"],
            ["Credits", `${t.credits} of ${available} available`],
            [
              "Cancelling",
              rules
                ? `Free until ${rules.cancel_free_hours} hours before. Later, ${rules.late_cancel_charge_pct}% of the credits are used. Missing the session uses ${rules.no_show_charge_pct}%.`
                : "…",
            ],
          ]}
        />
        <div className="my-6 space-y-4 rounded-lg bg-muted p-4">
          <DataRules />
          <Check checked={ack} onChange={setAck}>
            I will follow these rules in this session.
          </Check>
        </div>
        <Busy
          size="lg"
          busy={book.isPending}
          disabled={!who || !software || !slot || !ack}
          onClick={() => book.mutate()}
        >
          Request session
        </Busy>
        {(!who || !software || !slot || !ack) && (
          <p className="mt-2 text-sm text-muted-foreground">
            Still needed:{" "}
            {[
              !who && "an instructor",
              !software && "your software",
              !slot && "a time",
              !ack && "the data-sharing rules",
            ]
              .filter(Boolean)
              .join(", ")}
            .
          </p>
        )}
      </Panel>
    </div>
  );
}
