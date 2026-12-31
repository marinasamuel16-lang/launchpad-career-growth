import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { db } from "@/integrations/supabase/client";
import { BOOKING, rpc, useRows, useSettings, type Booking } from "@/lib/api";
import { label, minutes, when } from "@/lib/format";
import { SessionStatus } from "@/components/sessions";
import { FormModal } from "@/components/forms";
import { Empty, Field, Load, Page, Select, Status, Table, Tabs } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
type T = "review" | "upcoming" | "past";
export const Route = createFileRoute("/_member/admin/sessions")({ component: Sessions });
function Sessions() {
  const [tab, setTab] = useState<T>("review");
  const [open, setOpen] = useState<Booking | null>(null);
  const q = useRows<Booking[]>(["admin_bookings", tab], () => {
    const s = db()
      .from("bookings")
      .select(BOOKING + ", organizations(name)")
      .limit(300);
    return tab === "review"
      ? s.eq("needs_resolution", true).order("starts_at")
      : tab === "upcoming"
        ? s.in("status", ["requested", "confirmed"]).order("starts_at")
        : s.not("status", "in", "(requested,confirmed)").order("starts_at", { ascending: false });
  });
  return (
    <Page
      title="Sessions"
      intro="Settle anything that went wrong. Credits and pay always follow the outcome you choose."
    >
      <Tabs
        value={tab}
        onChange={setTab}
        items={[
          ["review", "Needs a decision"],
          ["upcoming", "Upcoming"],
          ["past", "Past"],
        ]}
      />
      <Load q={q}>
        {(bs) =>
          bs.length === 0 ? (
            <Empty title={tab === "review" ? "No sessions need a decision" : "No sessions"} />
          ) : (
            <Table
              caption="Sessions"
              head={["When", "Session", "Professional", "Student", "Credits", "Status", ""]}
            >
              {bs.map((b) => (
                <tr key={b.id}>
                  <td className="whitespace-nowrap">{when(b.starts_at)}</td>
                  <td>
                    <span className="font-medium">{b.title}</span>
                    {b.status_note && (
                      <span className="block text-muted-foreground">{b.status_note}</span>
                    )}
                  </td>
                  <td>
                    {b.learner?.full_name}
                    <span className="block text-muted-foreground">{b.organizations?.name}</span>
                  </td>
                  <td>{b.instructor?.full_name}</td>
                  <td>{b.credits}</td>
                  <td>
                    <SessionStatus b={b} />
                  </td>
                  <td className="text-right">
                    {!["requested", "declined", "expired"].includes(b.status) &&
                      Date.parse(b.starts_at) < Date.now() && (
                        <Button
                          size="sm"
                          variant={b.needs_resolution ? "default" : "outline"}
                          onClick={() => setOpen(b)}
                        >
                          {b.needs_resolution ? "Resolve" : "Change outcome"}
                        </Button>
                      )}
                  </td>
                </tr>
              ))}
            </Table>
          )
        }
      </Load>
      {open && <Resolve b={open} onClose={() => setOpen(null)} />}
    </Page>
  );
}
function Resolve({ b, onClose }: { b: Booking; onClose: () => void }) {
  const { data: s } = useSettings();
  const full = minutes(b.starts_at, b.ends_at);
  const preset = (o: string) =>
    ({
      completed: [b.credits, full],
      cancelled: [0, 0],
      incomplete: [0, full],
      no_show_instructor: [0, 0],
      no_show_learner: [Math.ceil((b.credits * (s?.no_show_charge_pct ?? 100)) / 100), full],
    })[o] as [number, number];
  const [out, setOut] = useState("completed");
  const [[credits, pay], setNums] = useState<[number, number]>(preset("completed"));
  return (
    <FormModal
      title="Decide this session"
      note={`${b.title}, ${when(b.starts_at)}. ${b.status_note}`}
      button="Save decision"
      done="Decision saved. Credits and pay are settled."
      onClose={onClose}
      run={(f) =>
        rpc("admin_resolve_session", {
          p_booking: b.id,
          p_status: out,
          p_credits: credits,
          p_pay_minutes: pay,
          p_note: f.note,
        })
      }
    >
      <Field label="Outcome">
        {(p) => (
          <Select
            {...p}
            value={out}
            onChange={(e) => {
              setOut(e.target.value);
              setNums(preset(e.target.value));
            }}
          >
            {["completed", "incomplete", "no_show_learner", "no_show_instructor", "cancelled"].map(
              (o) => (
                <option key={o} value={o}>
                  {label(o)}
                </option>
              ),
            )}
          </Select>
        )}
      </Field>
      <div className="grid grid-cols-2 gap-4">
        <Field label="Credits to charge" hint={`Session uses ${b.credits}`}>
          {(p) => (
            <Input
              {...p}
              type="number"
              min={0}
              max={b.credits}
              value={credits}
              onChange={(e) => setNums([Number(e.target.value), pay])}
            />
          )}
        </Field>
        <Field label="Minutes to pay" hint={`Session was ${full}`}>
          {(p) => (
            <Input
              {...p}
              type="number"
              min={0}
              max={480}
              value={pay}
              onChange={(e) => setNums([credits, Number(e.target.value)])}
            />
          )}
        </Field>
      </div>
      <Field label="Note, seen by both people">
        {(p) => <Textarea {...p} name="note" required minLength={5} maxLength={1000} rows={3} />}
      </Field>
    </FormModal>
  );
}
