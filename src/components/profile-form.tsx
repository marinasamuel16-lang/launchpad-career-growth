import { useState, type FormEvent } from "react";
import { db } from "@/integrations/supabase/client";
import { rows, useAction, useRows, type Me } from "@/lib/api";
import { list, localZone } from "@/lib/format";
import { Busy, Field, Load, Select } from "@/components/kit";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";

export const INDUSTRIES = [
  "Aerospace",
  "Automotive",
  "Biotechnology",
  "Consumer goods",
  "Education",
  "Energy",
  "Financial services",
  "Healthcare",
  "Manufacturing",
  "Medical devices",
  "Pharmaceuticals",
  "Professional services",
  "Public sector",
  "Technology",
  "Other",
];
export const FUNCTIONS = [
  "Engineering",
  "Finance",
  "Human resources",
  "IT",
  "Legal",
  "Marketing",
  "Operations",
  "Product",
  "Project management",
  "Quality",
  "Regulatory",
  "Research and development",
  "Sales",
  "Other",
];
export const LEADERSHIP = [
  "Individual contributor",
  "Team lead",
  "Manager",
  "Director",
  "Vice president",
  "Executive",
];
type P = { full_name: string; headline: string; bio: string; timezone: string };
type Extra = Record<string, string | number | string[] | null>;
const joined = (v: unknown) => (Array.isArray(v) ? v.join(", ") : v == null ? "" : String(v));

export function ProfileForm({
  me,
  button = "Save profile",
  after,
}: {
  me: Me;
  button?: string;
  after?: () => Promise<unknown> | void;
}) {
  const eic = me.kind === "eic",
    table = eic ? "eic_profiles" : "professional_profiles";
  const q = useRows<[P, Extra | null]>(["profile", me.id], async () => {
    const [a, b] = await Promise.all([
      db().from("profiles").select("full_name,headline,bio,timezone").eq("id", me.id).single(),
      db().from(table).select("*").eq("user_id", me.id).maybeSingle(),
    ]);
    return { data: [a.data, b.data], error: a.error ?? b.error };
  });
  return (
    <Load q={q}>
      {([p, x]) => (
        <Form me={me} eic={eic} table={table} p={p} x={x ?? {}} button={button} after={after} />
      )}
    </Load>
  );
}
function Form({
  me,
  eic,
  table,
  p,
  x,
  button,
  after,
}: {
  me: Me;
  eic: boolean;
  table: string;
  p: P;
  x: Extra;
  button: string;
  after?: () => Promise<unknown> | void;
}) {
  const zones = Intl.supportedValuesOf("timeZone");
  const [zone, setZone] = useState(me.onboarded ? p.timezone : localZone());
  const save = useAction(
    async (f: Record<string, string>) => {
      const extra = eic
        ? {
            university: f.university,
            major: f.major,
            graduation_year: f.graduation_year ? Number(f.graduation_year) : null,
            interests: list(f.interests),
            career_aspirations: f.career_aspirations,
            can_teach: list(f.can_teach),
            wants_to_learn: list(f.wants_to_learn),
          }
        : {
            job_title: f.job_title,
            industry: f.industry,
            job_function: f.job_function,
            education: f.education,
            leadership: f.leadership,
            expertise: list(f.expertise),
            can_teach: list(f.can_teach),
            wants_to_learn: list(f.wants_to_learn),
          };
      await rows(
        db()
          .from("profiles")
          .update({
            full_name: f.full_name.trim(),
            headline: f.headline,
            bio: f.bio,
            timezone: zone,
          })
          .eq("id", me.id),
      );
      const changed = await rows<unknown[]>(
        db().from(table).update(extra).eq("user_id", me.id).select("user_id"),
      );
      if (!changed.length)
        await rows(
          db()
            .from(table)
            .insert({ ...extra, user_id: me.id }),
        );
      await after?.();
    },
    me.onboarded ? "Your profile is saved." : undefined,
  );
  const submit = (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    save.mutate(Object.fromEntries(new FormData(e.currentTarget)) as Record<string, string>);
  };
  const T = (
    name: string,
    label: string,
    o: { hint?: string; required?: boolean; max?: number; type?: string; wide?: boolean } = {},
  ) => (
    <Field label={label} hint={o.hint} className={o.wide ? "sm:col-span-2" : ""}>
      {(a) => (
        <Input
          {...a}
          name={name}
          type={o.type}
          min={o.type === "number" ? 1990 : undefined}
          max={o.type === "number" ? 2045 : undefined}
          required={o.required}
          maxLength={o.max ?? 160}
          defaultValue={joined((p as Extra)[name] ?? x[name])}
        />
      )}
    </Field>
  );
  const S = (name: string, label: string, options: string[]) => (
    <Field label={label}>
      {(a) => (
        <Select {...a} name={name} defaultValue={joined(x[name])}>
          <option value="">Choose one</option>
          {options.map((o) => (
            <option key={o}>{o}</option>
          ))}
        </Select>
      )}
    </Field>
  );
  const comma = "Separate with commas.";
  return (
    <form onSubmit={submit} className="grid gap-5 sm:grid-cols-2">
      {T("full_name", "Full name", { required: true, max: 120 })}
      {T("headline", "Headline", {
        hint: eic
          ? "For example: Biomedical engineering student who builds with data"
          : "For example: Quality leader in medical devices",
      })}
      {eic ? (
        <>
          {T("university", "University")}
          {T("major", "Major or field")}
          {T("graduation_year", "Graduation year", { type: "number" })}
          {T("interests", "Professional interests", { hint: comma, max: 500 })}
        </>
      ) : (
        <>
          {T("job_title", "Job title")}
          {S("industry", "Industry", INDUSTRIES)}
          {S("job_function", "Job function", FUNCTIONS)}
          {S("leadership", "Leadership experience", LEADERSHIP)}
          {T("education", "Education", { max: 200 })}
          {T("expertise", "Areas of expertise", { hint: comma, max: 500 })}
        </>
      )}
      {T("can_teach", "What I can teach", { hint: comma, max: 500 })}
      {T("wants_to_learn", "What I want to learn", { hint: comma, max: 500 })}
      {eic && (
        <Field label="Career goals" className="sm:col-span-2">
          {(a) => (
            <Textarea
              {...a}
              name="career_aspirations"
              rows={3}
              maxLength={1000}
              defaultValue={joined(x.career_aspirations)}
            />
          )}
        </Field>
      )}
      <Field
        label="About me"
        className="sm:col-span-2"
        hint="Please leave out confidential information about your employer."
      >
        {(a) => <Textarea {...a} name="bio" rows={4} maxLength={1500} defaultValue={p.bio} />}
      </Field>
      <Field label="Time zone">
        {(a) => (
          <Select {...a} value={zone} onChange={(e) => setZone(e.target.value)}>
            {!zones.includes(zone) && <option>{zone}</option>}
            {zones.map((z) => (
              <option key={z} value={z}>
                {z.replaceAll("_", " ")}
              </option>
            ))}
          </Select>
        )}
      </Field>
      <div className="sm:col-span-2">
        <Busy type="submit" busy={save.isPending}>
          {button}
        </Busy>
      </div>
    </form>
  );
}
