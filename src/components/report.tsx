import { useState } from "react";
import { useRpc } from "@/lib/api";
import { csv, downloadFile, plural } from "@/lib/format";
import { Empty, Field, Load, Panel, Stats, Table } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";

const iso = (d: Date) =>
  `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
export function usePeriod(days = 90) {
  const [from, setFrom] = useState(() => iso(new Date(Date.now() - days * 864e5)));
  const [to, setTo] = useState(() => iso(new Date()));
  const end = new Date(`${to || iso(new Date())}T00:00`);
  end.setDate(end.getDate() + 1);
  const args = {
    p_from: new Date(`${from || "2026-01-01"}T00:00`).toISOString(),
    p_to: end.toISOString(),
  };
  const picker = (
    <div className="flex flex-wrap gap-3">
      <Field label="From">
        {(p) => (
          <Input
            {...p}
            type="date"
            max={to}
            value={from}
            onChange={(e) => setFrom(e.target.value)}
          />
        )}
      </Field>
      <Field label="To">
        {(p) => (
          <Input {...p} type="date" min={from} value={to} onChange={(e) => setTo(e.target.value)} />
        )}
      </Field>
    </div>
  );
  return { args, picker, from, to };
}
type Report = {
  min_group: number;
  employees: number;
  participants: number;
  completed: number;
  upcoming: number;
  hours: number;
  by_module: { title: string; sessions: number; credits: number }[];
  reviewers: number;
  satisfaction: number | null;
  confidence_before: number | null;
  confidence_after: number | null;
  minutes_saved: number | null;
  pre_score: number | null;
  post_score: number | null;
  post_pass_rate: number | null;
};
export function CompanyReport({ org, name }: { org: string; name: string }) {
  const { args, picker, from, to } = usePeriod();
  const q = useRpc<Report>("org_report", { p_org: org, ...args });
  const hidden = "Not enough answers";
  const save = (r: Report) =>
    downloadFile(
      `exchange-report-${from}-to-${to}.csv`,
      "text/csv",
      csv(
        ["Measure", "Value"],
        [
          ["Company", name],
          ["From", from],
          ["To", to],
          ["Employees in workspace", r.employees],
          ["Participants", r.participants],
          ["Sessions completed", r.completed],
          ["Hours of learning", r.hours],
          ...r.by_module.flatMap(
            (m) =>
              [
                [`${m.title}, sessions`, m.sessions],
                [`${m.title}, credits`, m.credits],
              ] as [string, number][],
          ),
          ["Average satisfaction (of 5)", r.satisfaction ?? hidden],
          ["Confidence before (of 5)", r.confidence_before ?? hidden],
          ["Confidence after (of 5)", r.confidence_after ?? hidden],
          ["Estimated minutes saved a week, self-reported", r.minutes_saved ?? hidden],
          ["Pre-session score %", r.pre_score ?? hidden],
          ["Post-session score %", r.post_score ?? hidden],
          ["Knowledge check pass rate %", r.post_pass_rate ?? hidden],
        ],
      ),
    );
  return (
    <>
      <div className="flex flex-wrap items-end justify-between gap-4">
        {picker}
        <Button variant="outline" disabled={!q.data} onClick={() => q.data && save(q.data)}>
          Download CSV
        </Button>
      </div>
      <Load q={q}>
        {(r) => (
          <>
            <Stats
              items={[
                {
                  label: "People taking part",
                  value: r.participants,
                  note: `of ${plural(r.employees, "active member")}`,
                },
                { label: "Sessions completed", value: r.completed },
                { label: "Hours of learning", value: r.hours },
                { label: "Upcoming sessions", value: r.upcoming },
              ]}
            />
            <Panel
              title="Outcomes"
              note={`Averages appear once at least ${r.min_group} people have answered, so nobody can be singled out. Time saved is each person's own estimate.`}
            >
              <dl className="tnum grid gap-6 sm:grid-cols-2 lg:grid-cols-4">
                {(
                  [
                    ["Satisfaction", r.satisfaction && `${r.satisfaction} of 5`],
                    [
                      "Confidence",
                      r.confidence_before &&
                        r.confidence_after &&
                        `${r.confidence_before} to ${r.confidence_after} of 5`,
                    ],
                    [
                      "Skills check, before and after",
                      r.pre_score !== null &&
                        r.post_score !== null &&
                        `${r.pre_score}% to ${r.post_score}%`,
                    ],
                    ["Time saved a week", r.minutes_saved && `${r.minutes_saved} minutes`],
                  ] as [string, string | false | null | 0][]
                ).map(([k, v]) => (
                  <div key={k}>
                    <dt className="text-sm text-muted-foreground">{k}</dt>
                    <dd className={v ? "mt-1 text-xl font-semibold" : "mt-1 text-sm"}>
                      {v || hidden}
                    </dd>
                  </div>
                ))}
              </dl>
            </Panel>
            {r.by_module.length ? (
              <Table
                caption="Completed sessions by module"
                head={["Module", "Sessions", "Credits"]}
              >
                {r.by_module.map((m) => (
                  <tr key={m.title}>
                    <td>{m.title}</td>
                    <td>{m.sessions}</td>
                    <td>{m.credits}</td>
                  </tr>
                ))}
              </Table>
            ) : (
              <Empty title="No completed sessions in this period" />
            )}
          </>
        )}
      </Load>
    </>
  );
}
