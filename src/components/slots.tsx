import { useMemo, useState } from "react";
import { useRpc } from "@/lib/api";
import { day, localZone, time } from "@/lib/format";
import { Empty, Load } from "@/components/kit";
import { cn } from "@/lib/utils";

export function SlotPicker({
  person,
  purpose,
  minutes,
  value,
  onPick,
}: {
  person: string;
  purpose: "teaching" | "mentoring";
  minutes: number;
  value: string | null;
  onPick: (v: string) => void;
}) {
  const q = useRpc<string[]>("open_slots", {
    p_user: person,
    p_purpose: purpose,
    p_minutes: minutes,
  });
  const [chosen, setChosen] = useState<string | null>(null);
  const days = useMemo(() => {
    const m = new Map<string, string[]>();
    for (const s of q.data ?? []) {
      const d = day(s);
      m.set(d, [...(m.get(d) ?? []), s]);
    }
    return m;
  }, [q.data]);
  return (
    <Load q={q}>
      {(all) => {
        if (!all.length)
          return (
            <Empty title="No open times right now">Try again later or choose someone else.</Empty>
          );
        const d = chosen && days.has(chosen) ? chosen : [...days.keys()][0];
        const chip = (on: boolean) =>
          cn(
            "min-h-11 shrink-0 rounded-md border px-3.5 text-sm font-medium",
            on
              ? "border-primary bg-primary text-primary-foreground"
              : "bg-card hover:border-primary",
          );
        return (
          <div className="space-y-4">
            <div role="group" aria-label="Day" className="flex gap-2 overflow-x-auto pb-1">
              {[...days.keys()].map((k) => (
                <button
                  type="button"
                  key={k}
                  aria-pressed={k === d}
                  onClick={() => setChosen(k)}
                  className={chip(k === d)}
                >
                  {k}
                </button>
              ))}
            </div>
            <div role="group" aria-label={`Times on ${d}`} className="tnum flex flex-wrap gap-2">
              {days.get(d)!.map((s) => (
                <button
                  type="button"
                  key={s}
                  aria-pressed={s === value}
                  onClick={() => onPick(s)}
                  className={chip(s === value)}
                >
                  {time(s)}
                </button>
              ))}
            </div>
            <p className="text-sm text-muted-foreground">
              Shown in your time zone, {localZone().replaceAll("_", " ")}.
            </p>
          </div>
        );
      }}
    </Load>
  );
}
