import { rpc, useAction } from "@/lib/api";
import { LIMITS, NOT_CONFIRMED, PICKS, type Limits } from "@/lib/model";
import { date, list } from "@/lib/format";
import { Busy, Facts, Field, Panel, Select } from "@/components/kit";
import { values } from "@/components/forms";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";

/** The limits as people read them. Anything the company has not confirmed counts as not allowed. */
export const LimitFacts = ({ programs, limits }: { programs: string[]; limits: Limits }) => (
  <Facts
    items={[
      ["Programs", programs.join(", ")],
      ...LIMITS.map(
        ({ key, short }) =>
          [
            short,
            !limits[key] || limits[key].toLowerCase().startsWith(NOT_CONFIRMED.toLowerCase())
              ? "Not confirmed, so not allowed"
              : limits[key],
          ] as [string, string],
      ),
      ["Also off limits for this problem", limits.extra || null],
    ]}
  />
);

export function LimitsForm({
  org,
  programs,
  limits,
  setAt,
  onDone,
}: {
  org: string;
  programs: string[];
  limits: Limits;
  setAt: string | null;
  onDone?: () => void;
}) {
  const save = useAction(
    (f: Record<string, string>) =>
      rpc("set_digital_limits", {
        p_org: org,
        p_software: list(f.programs),
        p_limits: Object.fromEntries(LIMITS.map(({ key }) => [key, f[key]])),
      }),
    "Digital limits saved.",
    onDone,
  );
  return (
    <Panel
      title="Digital limits"
      note={`${setAt ? `Last saved ${date(setAt)}.` : "Not set yet. Credits can't be added until every question is answered."} Students see these before they accept a problem. If you don't know an answer yet, write “${NOT_CONFIRMED}”. It then counts as not allowed.`}
    >
      <form className="grid gap-5 sm:grid-cols-2" onSubmit={(e) => save.mutate(values(e))}>
        <Field
          className="sm:col-span-2"
          label="Which programs may be used?"
          hint="Separate with commas. Professionals choose from this list."
        >
          {(p) => (
            <Input
              {...p}
              name="programs"
              required
              minLength={2}
              maxLength={500}
              defaultValue={programs.join(", ")}
              placeholder="Microsoft Copilot, Excel for Microsoft 365"
            />
          )}
        </Field>
        {LIMITS.map((l) => (
          <Field key={l.key} label={l.ask} hint={l.hint}>
            {(p) =>
              l.pick ? (
                <Select {...p} name={l.key} required defaultValue={limits[l.key] ?? ""}>
                  <option value="" disabled>
                    Choose one
                  </option>
                  {PICKS.map((o) => (
                    <option key={o}>{o}</option>
                  ))}
                </Select>
              ) : (
                <Textarea
                  {...p}
                  name={l.key}
                  required
                  rows={2}
                  maxLength={1000}
                  defaultValue={limits[l.key] ?? ""}
                />
              )
            }
          </Field>
        ))}
        <div className="sm:col-span-2">
          <Busy type="submit" busy={save.isPending}>
            Save digital limits
          </Busy>
        </div>
      </form>
    </Panel>
  );
}
