import { createFileRoute } from "@tanstack/react-router";
import { db } from "@/integrations/supabase/client";
import { useRows } from "@/lib/api";
import { when } from "@/lib/format";
import { Empty, Load, Page, Table } from "@/components/kit";
type A = {
  id: number;
  action: string;
  entity: string;
  detail: Record<string, unknown>;
  created_at: string;
  actor: { full_name: string } | null;
};
export const Route = createFileRoute("/_member/admin/audit")({ component: Audit });
function Audit() {
  const q = useRows<A[]>(["audit"], () =>
    db()
      .from("audit_log")
      .select("*, actor:profiles!audit_log_actor_id_fkey(full_name)")
      .order("id", { ascending: false })
      .limit(300),
  );
  return (
    <Page
      title="Audit log"
      intro="The latest 300 administrative and financial changes. Entries can't be deleted."
    >
      <Load q={q}>
        {(xs) =>
          xs.length === 0 ? (
            <Empty title="Nothing recorded yet" />
          ) : (
            <Table caption="Audit log" head={["When", "Who", "Action", "Details"]}>
              {xs.map((x) => (
                <tr key={x.id}>
                  <td className="whitespace-nowrap">{when(x.created_at)}</td>
                  <td>{x.actor?.full_name ?? "System"}</td>
                  <td>{x.action.replace(".", ": ").replaceAll("_", " ")}</td>
                  <td className="max-w-md break-words text-muted-foreground">
                    {Object.entries(x.detail)
                      .filter(
                        ([, v]) =>
                          v !== null && typeof v !== "object" && !/^[0-9a-f-]{36}$/.test(String(v)),
                      )
                      .map(([k, v]) => `${k.replaceAll("_", " ")}: ${v}`)
                      .join(", ")}
                  </td>
                </tr>
              ))}
            </Table>
          )
        }
      </Load>
    </Page>
  );
}
