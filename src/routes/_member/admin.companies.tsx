import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { rpc, useAction, useRpc } from "@/lib/api";
import { date } from "@/lib/format";
import type { Limits } from "@/lib/model";
import { CompanyReport } from "@/components/report";
import { LimitsForm } from "@/components/limits";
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
  approved_software: string[];
  limits: Limits;
  limits_set_at: string | null;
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
  const [limits, setLimits] = useState<Company | null>(null);
  if (limits)
    return (
      <Page
        title={limits.name}
        intro="Settle these in the agreement with the company, before any credits are added."
        action={
          <Button variant="outline" onClick={() => setLimits(null)}>
            All companies
          </Button>
        }
      >
        <LimitsForm
          org={limits.id}
          programs={limits.approved_software}
          limits={limits.limits}
          setAt={limits.limits_set_at}
          onDone={() => setLimits(null)}
        />
      </Page>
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
    <Page
      title="Companies"
      intro="Approve a company and agree its digital limits before you add credits."
    >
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
                      <Button size="sm" variant="ghost" onClick={() => setLimits(c)}>
                        {c.limits_set_at ? "Limits" : "Set limits"}
                      </Button>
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
