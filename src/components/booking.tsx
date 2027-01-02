import { BRAND } from "@/lib/brand";
import { Link, useNavigate } from "@tanstack/react-router";
import { useRef, useState } from "react";
import { db } from "@/integrations/supabase/client";
import { rpc, useAction, useMe, useRows, useRpc, useSettings } from "@/lib/api";
import { plural, when } from "@/lib/format";
import { PROBLEM } from "@/lib/model";
import { LimitFacts } from "@/components/limits";
import { Busy, Check, DataRules, Empty, Facts, Field, Load, Panel, Select } from "@/components/kit";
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
  skill: string | null;
  approach: string | null;
};
export type Target = {
  title: string;
  credits: number;
  minutes: number;
  software: string[];
  module?: string;
  request?: {
    id: string;
    instructor: string;
    software: string;
    level: string;
    problem: Record<string, string>;
  };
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
  const [software, setSoftware] = useState(
    org?.approved_software.includes(t.request?.software ?? "") ? t.request!.software : "",
  );
  const [level, setLevel] = useState(t.request?.level ?? "beginner");
  const [problem, setProblem] = useState<Record<string, string>>(t.request?.problem ?? {});
  const told = PROBLEM.every((q) => q.optional || (problem[q.key] ?? "").trim().length >= 5);
  const [extra, setExtra] = useState("");
  const [limitsOk, setLimitsOk] = useState(false);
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
        p_problem: problem,
        p_extra_limit: extra,
        p_limits_confirmed: limitsOk,
        p_acknowledged: ack,
        p_client_key: key.current,
      }),
    "Request sent. Your credits are held until the student answers.",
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
  if (!org.limits_set_at)
    return (
      <Empty
        title="Your company's digital limits come first"
        action={
          org.role === "admin" ? (
            <Button asChild>
              <Link to="/app/company">Set the limits</Link>
            </Button>
          ) : undefined
        }
      >
        A student can only design a solution once they know which tools are allowed.
        {org.role !== "admin" && " Ask your company administrator to set them."}
      </Empty>
    );
  // The company's programs that suit this kind of problem come first, then the rest of its list.
  const suits = (o: string) =>
    t.software.some(
      (s) => o.toLowerCase().includes(s.toLowerCase()) || s.toLowerCase().includes(o.toLowerCase()),
    );
  const tools = [...org.approved_software].sort((a, b) => Number(suits(b)) - Number(suits(a)));
  const steps = t.request
    ? ["Your problem", "Digital limits", "Pick a time", "Confirm"]
    : ["Your problem", "Digital limits", "Choose a student", "Pick a time", "Confirm"];
  const step = (name: string) => `${steps.indexOf(name) + 1}. ${name}`;
  const needs = [
    !told && "your problem",
    !software && "a program",
    !limitsOk && "your digital limits",
    !who && "a student",
    !slot && "a time",
    !ack && "the data-sharing rules",
  ].filter(Boolean);
  return (
    <div className="space-y-6">
      <Panel
        title={step("Your problem")}
        note="Describe it in general terms. Leave out company data, names, customers and anything confidential."
      >
        <div className="grid gap-5 sm:grid-cols-2">
          {PROBLEM.map((q) => (
            <Field
              key={q.key}
              label={q.ask}
              hint={q.hint}
              className={q.key === "slow" ? "sm:col-span-2" : undefined}
            >
              {(p) => (
                <Textarea
                  {...p}
                  rows={q.key === "slow" ? 3 : 2}
                  maxLength={1000}
                  value={problem[q.key] ?? ""}
                  onChange={(e) => setProblem({ ...problem, [q.key]: e.target.value })}
                />
              )}
            </Field>
          ))}
          <Field label="How comfortable are you with tools like this?">
            {(p) => (
              <Select {...p} value={level} onChange={(e) => setLevel(e.target.value)}>
                <option value="beginner">Beginner</option>
                <option value="intermediate">Intermediate</option>
                <option value="advanced">Advanced</option>
              </Select>
            )}
          </Field>
        </div>
      </Panel>
      <Panel
        title={step("Digital limits")}
        note={`Set by ${org.name}. The solution is designed to fit these, and the student reads them before accepting.`}
      >
        <LimitFacts programs={org.approved_software} limits={org.limits} />
        <div className="mt-6 grid gap-5 sm:grid-cols-2">
          <Field label="Which program do you mainly use for this?">
            {(p) => (
              <Select {...p} value={software} onChange={(e) => setSoftware(e.target.value)}>
                <option value="">Choose one</option>
                {tools.map((s) => (
                  <option key={s}>{s}</option>
                ))}
              </Select>
            )}
          </Field>
          <Field label="Anything else off limits for this problem? (optional)">
            {(p) => (
              <Textarea
                {...p}
                rows={2}
                maxLength={1000}
                value={extra}
                onChange={(e) => setExtra(e.target.value)}
              />
            )}
          </Field>
        </div>
        <div className="mt-5">
          <Check checked={limitsOk} onChange={setLimitsOk}>
            These limits are right for this problem.
          </Check>
        </div>
      </Panel>
      {!t.request && (
        <Panel
          title={step("Choose a student")}
          note="Pick someone who solves this kind of problem. They accept only what they believe they can solve."
        >
          <Load q={people}>
            {(ps) =>
              ps.length === 0 ? (
                <Empty title="No students are open for this yet">
                  New students are being reviewed. Please check back soon.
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
                          {p.skill && <span className="mt-2 block font-medium">{p.skill}</span>}
                          {(p.approach || p.bio) && (
                            <span className="mt-1 block text-sm">{p.approach || p.bio}</span>
                          )}
                          <span className="tnum mt-2 block text-sm text-muted-foreground">
                            {p.reviews > 0
                              ? `Rated ${p.rating} of 5 by ${plural(p.reviews, "professional")}`
                              : `New on ${BRAND}`}
                          </span>
                        </span>
                      </label>
                    </div>
                  ))}
                </div>
              )
            }
          </Load>
        </Panel>
      )}
      <Panel title={step("Pick a time")}>
        {who ? (
          <SlotPicker
            person={who}
            purpose="teaching"
            minutes={t.minutes}
            value={slot}
            onPick={setSlot}
          />
        ) : (
          <p className="text-muted-foreground">Choose a student to see open times.</p>
        )}
      </Panel>
      <Panel title={step("Confirm")}>
        <Facts
          items={[
            ["Kind of problem", t.title],
            ["Your problem", problem.slow?.trim() || "Not described yet"],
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
          disabled={needs.length > 0}
          onClick={() => book.mutate()}
        >
          Request session
        </Busy>
        {needs.length > 0 && (
          <p className="mt-2 text-sm text-muted-foreground">Still needed: {needs.join(", ")}.</p>
        )}
      </Panel>
    </div>
  );
}
