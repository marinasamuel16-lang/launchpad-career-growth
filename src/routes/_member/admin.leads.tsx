import { createFileRoute } from "@tanstack/react-router";
import { db } from "@/integrations/supabase/client";
import { rpc, useAction, useRows } from "@/lib/api";
import { date, label } from "@/lib/format";
import { Empty, Load, Page, Select } from "@/components/kit";
type L = {
  id: string;
  full_name: string;
  email: string;
  company: string;
  role: string;
  team_size: string;
  message: string;
  status: string;
  created_at: string;
};
export const Route = createFileRoute("/_member/admin/leads")({ component: Leads });
function Leads() {
  const q = useRows<L[]>(["admin_leads"], () =>
    db().from("demo_requests").select("*").order("created_at", { ascending: false }).limit(300),
  );
  const set = useAction(
    (a: { id: string; s: string }) => rpc("admin_update_lead", { p_id: a.id, p_status: a.s }),
    "Saved.",
  );
  return (
    <Page title="Pilot inquiries" intro="Requests from the public site. Reply from your own email.">
      <Load q={q}>
        {(xs) =>
          xs.length === 0 ? (
            <Empty title="No inquiries yet" />
          ) : (
            <ul className="divide-y rounded-xl border bg-card">
              {xs.map((x) => (
                <li key={x.id} className="flex flex-wrap items-start justify-between gap-4 p-5">
                  <div className="max-w-2xl">
                    <p className="font-semibold">{x.company}</p>
                    <p className="text-sm">
                      {x.full_name}
                      {x.role && `, ${x.role}`}.{" "}
                      <a className="text-primary underline" href={`mailto:${x.email}`}>
                        {x.email}
                      </a>
                    </p>
                    <p className="text-sm text-muted-foreground">
                      {date(x.created_at)}
                      {x.team_size && `, team of ${x.team_size}`}
                    </p>
                    {x.message && <p className="mt-2">{x.message}</p>}
                  </div>
                  <Select
                    aria-label={`Status of ${x.company}`}
                    className="w-36"
                    value={x.status}
                    onChange={(e) => set.mutate({ id: x.id, s: e.target.value })}
                  >
                    {["new", "contacted", "won", "closed"].map((s) => (
                      <option key={s} value={s}>
                        {label(s)}
                      </option>
                    ))}
                  </Select>
                </li>
              ))}
            </ul>
          )
        }
      </Load>
    </Page>
  );
}
