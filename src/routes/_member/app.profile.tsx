import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { db } from "@/integrations/supabase/client";
import { rows, rpc, useAction, useMe, useRows } from "@/lib/api";
import { ProfileForm } from "@/components/profile-form";
import { Busy, Load, Modal, Page, Panel } from "@/components/kit";
import { Button } from "@/components/ui/button";
export const Route = createFileRoute("/_member/app/profile")({ component: Profile });
function Profile() {
  const { data: me } = useMe();
  const [ask, setAsk] = useState(false);
  const q = useRows<{ blocked_id: string }[]>(["blocks", me!.id], () =>
    db().from("user_blocks").select("blocked_id"),
  );
  const unblock = useAction(
    (id: string) => rows(db().from("user_blocks").delete().eq("blocked_id", id)),
    "Unblocked.",
  );
  const remove = useAction(
    () => rpc("request_account_deletion"),
    "Request sent. LaunchPad will confirm once your account is deleted.",
    () => setAsk(false),
  );
  return (
    <Page title="Profile" intro="People you book, teach or talk with can see this.">
      <Panel>
        <ProfileForm me={me!} />
      </Panel>
      <Panel
        title="Blocked people"
        note="Blocked people can't find you, book you or ask for a conversation."
      >
        <Load q={q}>
          {(b) =>
            b.length === 0 ? (
              <p className="text-sm text-muted-foreground">You haven't blocked anyone.</p>
            ) : (
              <ul className="space-y-2">
                {b.map((x, i) => (
                  <li key={x.blocked_id} className="flex items-center justify-between text-sm">
                    <span>Blocked member {i + 1}</span>
                    <Button
                      size="sm"
                      variant="outline"
                      onClick={() => unblock.mutate(x.blocked_id)}
                    >
                      Unblock
                    </Button>
                  </li>
                ))}
              </ul>
            )
          }
        </Load>
      </Panel>
      <Panel
        title="Delete your account"
        note="We remove your profile and free-text notes. Credit and pay records stay, without your name, because the law requires financial records."
      >
        <Button variant="outline" onClick={() => setAsk(true)}>
          Request deletion
        </Button>
      </Panel>
      <Modal
        open={ask}
        onClose={() => setAsk(false)}
        title="Request account deletion?"
        note="LaunchPad closes any open sessions first, then deletes your details."
      >
        <div className="flex justify-end gap-2">
          <Button variant="outline" onClick={() => setAsk(false)}>
            Keep my account
          </Button>
          <Busy variant="destructive" busy={remove.isPending} onClick={() => remove.mutate()}>
            Request deletion
          </Busy>
        </div>
      </Modal>
    </Page>
  );
}
