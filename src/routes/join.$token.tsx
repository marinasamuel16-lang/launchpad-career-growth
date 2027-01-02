import { BRAND } from "@/lib/brand";
import { createFileRoute, Link, useNavigate } from "@tanstack/react-router";
import { rpc, useAction, useRpc } from "@/lib/api";
import { useSession } from "@/hooks/use-session";
import { Site } from "@/components/site";
import { Busy, Load } from "@/components/kit";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/join/$token")({
  ssr: false,
  head: () => ({
    meta: [{ title: `Join your company | ${BRAND}` }, { name: "referrer", content: "no-referrer" }],
  }),
  component: Join,
});
function Join() {
  const { token } = Route.useParams();
  const session = useSession();
  const navigate = useNavigate();
  const invite = useRpc<{ company: string; role: string } | null>("preview_invite", {
    p_token: token,
  });
  const accept = useAction(
    () => rpc("accept_invite", { p_token: token }),
    "Welcome. You have joined your company workspace.",
    () => navigate({ to: "/app" }),
  );
  const next = `/join/${token}`;
  return (
    <Site>
      <div className="mx-auto max-w-lg px-4 py-20 text-center">
        <Load q={invite}>
          {(i) =>
            i === null ? (
              <>
                <h1 className="text-3xl font-semibold">This invitation has ended</h1>
                <p className="mt-3 text-muted-foreground">
                  It has expired, was withdrawn or was already used. Ask your company administrator
                  for a new link.
                </p>
              </>
            ) : (
              <>
                <h1 className="text-3xl font-semibold">
                  Join {i.company} on {BRAND}
                </h1>
                <p className="mt-3 text-muted-foreground">
                  Use the email address your invitation was sent to.
                </p>
                <div className="mt-8 flex flex-wrap justify-center gap-3">
                  {session ? (
                    <Busy size="lg" busy={accept.isPending} onClick={() => accept.mutate()}>
                      Accept invitation
                    </Busy>
                  ) : (
                    <>
                      <Button asChild size="lg">
                        <Link to="/auth" search={{ mode: "signup", as: "professional", next }}>
                          Create an account
                        </Link>
                      </Button>
                      <Button asChild size="lg" variant="outline">
                        <Link to="/auth" search={{ next }}>
                          Sign in
                        </Link>
                      </Button>
                    </>
                  )}
                </div>
                {session && (
                  <p className="mt-4 text-sm text-muted-foreground">
                    Signed in as {session.user.email}
                  </p>
                )}
              </>
            )
          }
        </Load>
      </div>
    </Site>
  );
}
