import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { rpc, useAction, useRpc } from "@/lib/api";
import { date } from "@/lib/format";
import { CompanyReport } from "@/components/report";
import { Busy, Empty, Load, Page, Status, Table } from "@/components/kit";
import { Button } from "@/components/ui/button";
export type Company = {
  id: string;
  name: string;
  industry: string;
  status: string;
  people: number;
  available: number;
  reserved: number;
  redeemed: number;
  purchased: number;
  created_at: string;
};
export const Route = createFileRoute("/_member/admin/companies")({ component: Companies });
function Companies() {
  const q = useRpc<Company[]>("admin_companies");
  const [show, setShow] = useState<Company | null>(null);
  const set = useAction(
    (a: { id: string; s: string }) =>
      rpc("admin_set_organization_status", { p_org: a.id, p_status: a.s }),
    "Saved.",
  );
  if (show)
    return (
      <Page
        title={show.name}
        intro="The same report the company's administrator sees."
        action={
          <Button variant="outline" onClick={() => setShow(null)}>
            All companies
          </Button>
        }
      >
        <CompanyReport org={show.id} name={show.name} />
      </Page>
    );
  return (
    <Page title="Companies" intro="Approve a company before it can buy credits or book.">
      <Load q={q}>
        {(cs) =>
          cs.length === 0 ? (
            <Empty title="No companies yet" />
          ) : (
            <Table
              caption="Companies"
              head={[
                "Company",
                "Status",
                "People",
                "Purchased",
                "Available",
                "Held",
                "Used",
                "Joined",
                "",
              ]}
            >
              {cs.map((c) => (
                <tr key={c.id}>
                  <td>
                    <span className="font-medium">{c.name}</span>
                    <span className="block text-muted-foreground">{c.industry}</span>
                  </td>
                  <td>
                    <Status s={c.status} />
                  </td>
                  <td>{c.people}</td>
                  <td>{c.purchased}</td>
                  <td>{c.available}</td>
                  <td>{c.reserved}</td>
                  <td>{c.redeemed}</td>
                  <td className="whitespace-nowrap">{date(c.created_at)}</td>
                  <td>
                    <div className="flex justify-end gap-2">
                      <Button size="sm" variant="ghost" onClick={() => setShow(c)}>
                        Report
                      </Button>
                      {c.status === "approved" ? (
                        <Busy
                          size="sm"
                          variant="outline"
                          busy={set.isPending}
                          onClick={() => set.mutate({ id: c.id, s: "suspended" })}
                        >
                          Suspend
                        </Busy>
                      ) : (
                        <Busy
                          size="sm"
                          busy={set.isPending}
                          onClick={() => set.mutate({ id: c.id, s: "approved" })}
                        >
                          Approve
                        </Busy>
                      )}
                    </div>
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
