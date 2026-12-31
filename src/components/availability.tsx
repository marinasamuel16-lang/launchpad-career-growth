import { useState, type FormEvent } from "react";
import { db } from "@/integrations/supabase/client";
import { rpc, useAction, useRows } from "@/lib/api";
import { day, localZone, plural, time } from "@/lib/format";
import { Busy, Empty, Field, Load, Panel, Select } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";

export function Availability({ me, purpose }: { me: string; purpose: "teaching" | "mentoring" }) {
  const q = useRows<{ id: string; starts_at: string; ends_at: string }[]>(
    ["windows", me, purpose],
    () =>
      db()
        .from("availability_windows")
        .select("id,starts_at,ends_at")
        .eq("user_id", me)
        .eq("purpose", purpose)
        .gt("ends_at", new Date().toISOString())
        .order("starts_at"),
  );
  const [error, setError] = useState("");
  const add = useAction(
    (w: { start: string; end: string }[]) =>
      rpc("add_availability", { p_purpose: purpose, p_windows: w }),
    (n) => `${plural(n as number, "time")} added.`,
  );
  const remove = useAction(
    (id: string) => rpc("remove_availability", { p_window: id }),
    "Removed.",
  );
  const submit = (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    const f = new FormData(e.currentTarget),
      d = String(f.get("date")),
      weeks = Number(f.get("weeks"));
    // Built from local wall-clock time, so "5 PM" stays 5 PM across a daylight-saving change.
    const at = (t: string, w: number) => {
      const x = new Date(`${d}T${t}`);
      x.setDate(x.getDate() + 7 * w);
      return x.toISOString();
    };
    const from = String(f.get("from")),
      to = String(f.get("to"));
    if (to <= from) return setError("The end time must be after the start time.");
    setError("");
    add.mutate(Array.from({ length: weeks }, (_, w) => ({ start: at(from, w), end: at(to, w) })));
  };
  const today = new Date();
  const min = `${today.getFullYear()}-${String(today.getMonth() + 1).padStart(2, "0")}-${String(today.getDate()).padStart(2, "0")}`;
  return (
    <Panel
      title={
        purpose === "teaching"
          ? "Times you can take problems"
          : "Times you are open to a conversation"
      }
      note={`In your time zone, ${localZone().replaceAll("_", " ")}. Removing a time doesn't affect sessions already booked.`}
    >
      <form
        onSubmit={submit}
        className="grid items-end gap-4 sm:grid-cols-2 lg:grid-cols-[1.3fr_1fr_1fr_1.3fr_auto]"
      >
        <Field label="Date">
          {(p) => <Input {...p} name="date" type="date" min={min} required />}
        </Field>
        <Field label="From">
          {(p) => (
            <Input {...p} name="from" type="time" step={1800} defaultValue="17:00" required />
          )}
        </Field>
        <Field label="To">
          {(p) => <Input {...p} name="to" type="time" step={1800} defaultValue="20:00" required />}
        </Field>
        <Field label="Repeat">
          {(p) => (
            <Select {...p} name="weeks">
              <option value="1">Just this once</option>
              <option value="4">Weekly for 4 weeks</option>
              <option value="8">Weekly for 8 weeks</option>
            </Select>
          )}
        </Field>
        <Busy type="submit" busy={add.isPending}>
          Add time
        </Busy>
      </form>
      {error && (
        <p role="alert" className="mt-3 text-sm text-destructive">
          {error}
        </p>
      )}
      <div className="mt-6">
        <Load q={q}>
          {(ws) =>
            ws.length === 0 ? (
              <Empty title="No times added yet">
                People can only book inside the times you add.
              </Empty>
            ) : (
              <ul className="tnum grid gap-2 sm:grid-cols-2">
                {ws.map((w) => (
                  <li
                    key={w.id}
                    className="flex items-center justify-between gap-3 rounded-lg border px-4 py-2 text-sm"
                  >
                    <span>
                      <span className="font-medium">{day(w.starts_at)}</span>, {time(w.starts_at)}{" "}
                      to {time(w.ends_at)}
                    </span>
                    <Button variant="ghost" size="sm" onClick={() => remove.mutate(w.id)}>
                      Remove<span className="sr-only"> {day(w.starts_at)}</span>
                    </Button>
                  </li>
                ))}
              </ul>
            )
          }
        </Load>
      </div>
    </Panel>
  );
}
