import { createFileRoute, Link } from "@tanstack/react-router";
import { db } from "@/integrations/supabase/client";
import { rows, useAction, useMe, useRows } from "@/lib/api";
import { when } from "@/lib/format";
import { Busy, Empty, Load, Page } from "@/components/kit";
import { cn } from "@/lib/utils";
type N = {
  id: number;
  title: string;
  body: string;
  link: string;
  read_at: string | null;
  created_at: string;
};
export const Route = createFileRoute("/_member/app/notifications")({ component: Notifications });
function Notifications() {
  const { data: me } = useMe();
  const q = useRows<N[]>(["notifications", me!.id], () =>
    db().from("notifications").select("*").order("id", { ascending: false }).limit(100),
  );
  const read = useAction((id?: number) => {
    const u = db()
      .from("notifications")
      .update({ read_at: new Date().toISOString() })
      .is("read_at", null);
    return rows(id ? u.eq("id", id) : u.eq("user_id", me!.id));
  });
  return (
    <Page
      title="Notifications"
      action={
        me!.unread > 0 && (
          <Busy variant="outline" busy={read.isPending} onClick={() => read.mutate(undefined)}>
            Mark all as read
          </Busy>
        )
      }
    >
      <Load q={q}>
        {(ns) =>
          ns.length === 0 ? (
            <Empty title="You're all caught up" />
          ) : (
            <ul className="divide-y rounded-xl border bg-card">
              {ns.map((n) => (
                <li key={n.id}>
                  <Link
                    to={n.link || "/app"}
                    onClick={() => !n.read_at && read.mutate(n.id)}
                    className="flex flex-wrap justify-between gap-x-6 gap-y-1 p-4 hover:bg-accent"
                  >
                    <span>
                      <span className={cn("block", !n.read_at && "font-semibold")}>
                        {n.title}
                        {!n.read_at && (
                          <span className="ml-2 text-xs font-medium text-primary">New</span>
                        )}
                      </span>
                      {n.body && <span className="text-sm text-muted-foreground">{n.body}</span>}
                    </span>
                    <span className="tnum text-sm text-muted-foreground">{when(n.created_at)}</span>
                  </Link>
                </li>
              ))}
            </ul>
          )
        }
      </Load>
    </Page>
  );
}
