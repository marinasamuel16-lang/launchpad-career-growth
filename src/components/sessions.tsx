import { Link } from "@tanstack/react-router";
import { db } from "@/integrations/supabase/client";
import { BOOKING, useRows, type Booking } from "@/lib/api";
import { minutes, when } from "@/lib/format";
import { Status } from "@/components/kit";

export const useBookings = (me: string) =>
  useRows<Booking[]>(["bookings", me], () =>
    db()
      .from("bookings")
      .select(BOOKING)
      .or(`learner_id.eq.${me},instructor_id.eq.${me}`)
      .order("starts_at", { ascending: false })
      .limit(300),
  );
export const isOpen = (b: Booking) => ["requested", "confirmed", "delivered"].includes(b.status);
/** Upcoming first and soonest first, then anything waiting on someone. */
export const upcoming = (bs: Booking[]) =>
  bs.filter(isOpen).sort((a, b) => a.starts_at.localeCompare(b.starts_at));

export const SessionStatus = ({ b, me }: { b: Booking; me?: string }) => (
  <Status s={b.status}>
    {b.status === "requested"
      ? b.instructor_id === me
        ? "Needs your answer"
        : "Waiting for instructor"
      : undefined}
  </Status>
);

export function SessionList({ items, me }: { items: Booking[]; me: string }) {
  return (
    <ul className="divide-y rounded-xl border bg-card">
      {items.map((b) => {
        const other = b.learner_id === me ? b.instructor : b.learner;
        return (
          <li key={b.id}>
            <Link
              to="/app/sessions/$id"
              params={{ id: b.id }}
              className="flex flex-wrap items-center justify-between gap-x-6 gap-y-2 p-4 hover:bg-accent sm:p-5"
            >
              <span className="min-w-0">
                <span className="block font-semibold">{b.title}</span>
                <span className="text-sm text-muted-foreground">
                  {b.learner_id === me ? "Taught by" : "Teaching"} {other?.full_name ?? "a member"},{" "}
                  {minutes(b.starts_at, b.ends_at)} minutes
                </span>
              </span>
              <span className="flex items-center gap-4">
                <span className="tnum text-sm">{when(b.starts_at)}</span>
                <SessionStatus b={b} me={me} />
              </span>
            </Link>
          </li>
        );
      })}
    </ul>
  );
}
