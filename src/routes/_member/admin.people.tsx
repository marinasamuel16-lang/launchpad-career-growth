import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { rpc, useRpc } from "@/lib/api";
import { date } from "@/lib/format";
import { FormModal } from "@/components/forms";
import { Empty, Field, Load, Page, Status, Table } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
type P = {
  id: string;
  email: string;
  full_name: string;
  kind: string;
  status: string;
  company: string | null;
  instructor: string | null;
  is_admin: boolean;
  deletion_requested_at: string | null;
  created_at: string;
};
export const Route = createFileRoute("/_member/admin/people")({ component: People });
function People() {
  const [text, setText] = useState("");
  const [search, setSearch] = useState("");
  const [open, setOpen] = useState<{ p: P; kind: "status" | "erase" } | null>(null);
  const q = useRpc<P[]>("admin_people", { p_search: search });
  return (
    <Page title="People">
      <form
        className="flex max-w-lg items-end gap-3"
        onSubmit={(e) => {
          e.preventDefault();
          setSearch(text.trim());
        }}
      >
        <Field className="flex-1" label="Search by name, email or company">
          {(p) => (
            <Input {...p} type="search" value={text} onChange={(e) => setText(e.target.value)} />
          )}
        </Field>
        <Button type="submit" variant="outline">
          Search
        </Button>
      </form>
      <Load q={q}>
        {(ps) =>
          ps.length === 0 ? (
            <Empty title="Nobody found" />
          ) : (
            <Table caption="People" head={["Name", "Type", "Company", "Joined", "Status", ""]}>
              {ps.map((p) => (
                <tr key={p.id}>
                  <td>
                    <span className="font-medium">{p.full_name || "No name yet"}</span>
                    <span className="block text-muted-foreground">{p.email}</span>
                  </td>
                  <td>
                    {p.kind === "eic" ? "Early-career" : "Professional"}
                    {p.instructor === "approved" && ", instructor"}
                    {p.is_admin && ", LaunchPad admin"}
                  </td>
                  <td>{p.company ?? ""}</td>
                  <td className="whitespace-nowrap">{date(p.created_at)}</td>
                  <td>
                    <Status s={p.status} />
                    {p.deletion_requested_at && (
                      <span className="mt-1 block text-xs text-destructive">
                        Asked for deletion {date(p.deletion_requested_at)}
                      </span>
                    )}
                  </td>
                  <td>
                    <div className="flex justify-end gap-2">
                      {!p.is_admin && (
                        <Button
                          size="sm"
                          variant="outline"
                          onClick={() => setOpen({ p, kind: "status" })}
                        >
                          {p.status === "active" ? "Suspend" : "Restore"}
                        </Button>
                      )}
                      {p.deletion_requested_at && !p.is_admin && (
                        <Button
                          size="sm"
                          variant="destructive"
                          onClick={() => setOpen({ p, kind: "erase" })}
                        >
                          Delete details
                        </Button>
                      )}
                    </div>
                  </td>
                </tr>
              ))}
            </Table>
          )
        }
      </Load>
      {open?.kind === "status" && (
        <FormModal
          title={
            open.p.status === "active"
              ? `Suspend ${open.p.full_name}?`
              : `Restore ${open.p.full_name}?`
          }
          note={
            open.p.status === "active"
              ? "They keep their records but can't use the platform. Resolve their open sessions separately."
              : undefined
          }
          button={open.p.status === "active" ? "Suspend" : "Restore"}
          danger={open.p.status === "active"}
          onClose={() => setOpen(null)}
          run={(f) =>
            rpc("admin_set_account_status", {
              p_user: open.p.id,
              p_status: open.p.status === "active" ? "suspended" : "active",
              p_reason: f.reason,
            })
          }
        >
          <Field label="Reason, kept in the audit log">
            {(p) => <Input {...p} name="reason" required minLength={3} maxLength={300} />}
          </Field>
        </FormModal>
      )}
      {open?.kind === "erase" && (
        <FormModal
          title={`Delete ${open.p.full_name}'s details?`}
          note={`This can't be undone. Their name, profile, notes and messages are removed. Financial records and session totals stay. Afterwards, delete their sign-in in Supabase under Authentication.`}
          button="Delete details"
          danger
          done="Details deleted."
          onClose={() => setOpen(null)}
          run={() => rpc("admin_anonymize_user", { p_user: open.p.id })}
        />
      )}
    </Page>
  );
}
