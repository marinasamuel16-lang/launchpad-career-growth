import {
  createFileRoute,
  Navigate,
  Outlet,
  useNavigate,
  useRouterState,
} from "@tanstack/react-router";
import { useEffect, useState } from "react";
import { rpc, useMe } from "@/lib/api";
import { useSession } from "@/hooks/use-session";
import { Shell } from "@/components/shell";
import { Load } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Onboarding } from "@/components/onboarding";
import { db } from "@/integrations/supabase/client";

export const Route = createFileRoute("/_member")({ ssr: false, component: Member });

function Member() {
  const session = useSession();
  const navigate = useNavigate();
  const [asked] = useState(() => location.pathname + location.search);
  useEffect(() => {
    if (session === null) navigate({ to: "/auth", search: { next: asked }, replace: true });
  }, [session, asked, navigate]);
  if (!session)
    return (
      <p role="status" className="p-10 text-center text-muted-foreground">
        Loading…
      </p>
    );
  return <SignedIn key={session.user.id} />;
}
function SignedIn() {
  const me = useMe();
  const path = useRouterState({ select: (s) => s.location.pathname });
  // Expired requests and finished sessions are closed whenever someone arrives.
  useEffect(() => {
    rpc("housekeeping").catch(() => undefined);
  }, []);
  return (
    <Load q={me}>
      {(m) => {
        if (!m || m.status !== "active")
          return (
            <main
              id="main-content"
              className="grid min-h-screen place-items-center px-4 text-center"
            >
              <div className="max-w-md">
                <h1 className="text-2xl font-semibold">
                  {m ? "Your account is suspended" : "We couldn't find your profile"}
                </h1>
                <p className="mt-2 text-muted-foreground">Please contact LaunchPad for help.</p>
                <Button className="mt-6" variant="outline" onClick={() => db().auth.signOut()}>
                  Sign out
                </Button>
              </div>
            </main>
          );
        if (!m.onboarded) return <Onboarding me={m} />;
        if (path.startsWith("/admin") && !m.is_admin) return <Navigate to="/app" replace />;
        return (
          <Shell me={m}>
            <Outlet />
          </Shell>
        );
      }}
    </Load>
  );
}
