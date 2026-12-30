import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { db } from "@/integrations/supabase/client";
import { rpc, useRows, type Person } from "@/lib/api";
import { label, when } from "@/lib/format";
import { FormModal } from "@/components/forms";
import { Empty, Field, Load, Page, Panel, Select, Status } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/textarea";
type I = {
  id: string;
  kind: string;
  description: string;
  session_stopped: boolean;
  status: string;
  resolution: string;
  created_at: string;
  reporter: Person | null;
  subject: Person | null;
  bookings: { title: string; starts_at: string } | null;
};
export const Route = createFileRoute("/_member/admin/incidents")({ component: Incidents });
function Incidents() {
  const [open, setOpen] = useState<I | null>(null);
  const q = useRows<I[]>(["admin_incidents"], () =>
    db()
      .from("incident_reports")
      .select(
        "*, reporter:profiles!incident_reports_reporter_id_fkey(id,full_name,headline), subject:profiles!incident_reports_subject_id_fkey(id,full_name,headline), bookings(title,starts_at)",
      )
      .order("status")
      .order("created_at", { ascending: false }),
  );
  return (
    <Page
      title="Incidents"
      intro="For a possible data disclosure, confirm the session stopped, ask people to delete anything shared, and tell the company's administrator."
    >
      <Load q={q}>
        {(xs) =>
          xs.length === 0 ? (
            <Empty title="No incidents reported" />
          ) : (
            <ul className="space-y-4">
              {xs.map((x) => (
                <li key={x.id}>
                  <Panel
                    title={label(x.kind)}
                    note={`Reported by ${x.reporter?.full_name ?? "a former member"} on ${when(x.created_at)}`}
                    action={<Status s={x.status} />}
                  >
                    <p className="whitespace-pre-wrap">{x.description}</p>
                    <p className="mt-3 text-sm text-muted-foreground">
                      {[
                        x.bookings && `Session: ${x.bookings.title}, ${when(x.bookings.starts_at)}`,
                        x.subject && `About: ${x.subject.full_name}`,
                        x.session_stopped && "The session was stopped",
                      ]
                        .filter(Boolean)
                        .join(". ")}
                    </p>
                    {x.resolution && (
                      <p className="mt-3 rounded-lg bg-muted p-3 text-sm">
                        Resolution: {x.resolution}
                      </p>
                    )}
                    <Button className="mt-5" variant="outline" onClick={() => setOpen(x)}>
                      Update
                    </Button>
                  </Panel>
                </li>
              ))}
            </ul>
          )
        }
      </Load>
      {open && (
        <FormModal
          title="Update incident"
          button="Save"
          onClose={() => setOpen(null)}
          run={(f) =>
            rpc("admin_update_incident", {
              p_incident: open.id,
              p_status: f.status,
              p_resolution: f.resolution,
            })
          }
        >
          <Field label="Status">
            {(p) => (
              <Select {...p} name="status" defaultValue={open.status}>
                <option value="open">Open</option>
                <option value="reviewing">Reviewing</option>
                <option value="resolved">Resolved</option>
              </Select>
            )}
          </Field>
          <Field label="What was done" hint="Leave out the confidential detail itself.">
            {(p) => (
              <Textarea
                {...p}
                name="resolution"
                rows={4}
                maxLength={2000}
                defaultValue={open.resolution}
              />
            )}
          </Field>
        </FormModal>
      )}
    </Page>
  );
}
