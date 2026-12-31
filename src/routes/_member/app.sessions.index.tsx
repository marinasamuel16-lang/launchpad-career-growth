import { createFileRoute, Link } from "@tanstack/react-router";
import { useMe } from "@/lib/api";
import { Empty, Load, Page } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { isOpen, SessionList, upcoming, useBookings } from "@/components/sessions";

export const Route = createFileRoute("/_member/app/sessions/")({ component: Sessions });
function Sessions() {
  const { data: me } = useMe();
  const q = useBookings(me!.id);
  return (
    <Page title="Sessions" intro="Times are shown in your own time zone.">
      <Load q={q}>
        {(bs) =>
          bs.length === 0 ? (
            <Empty
              title="No sessions yet"
              action={
                me!.kind === "professional" ? (
                  <Button asChild>
                    <Link to="/app/catalog">Bring a problem</Link>
                  </Button>
                ) : undefined
              }
            >
              {me!.kind === "eic"
                ? "When a professional requests a session with you, it appears here."
                : "Bring a problem and choose a student to book your first one."}
            </Empty>
          ) : (
            <>
              <section>
                <h2 className="mb-3 text-lg font-semibold">Open</h2>
                {upcoming(bs).length ? (
                  <SessionList items={upcoming(bs)} me={me!.id} />
                ) : (
                  <Empty title="Nothing open right now" />
                )}
              </section>
              {bs.some((b) => !isOpen(b)) && (
                <section>
                  <h2 className="mb-3 text-lg font-semibold">History</h2>
                  <SessionList items={bs.filter((b) => !isOpen(b))} me={me!.id} />
                </section>
              )}
            </>
          )
        }
      </Load>
    </Page>
  );
}
