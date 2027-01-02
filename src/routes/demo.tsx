import { BRAND } from "@/lib/brand";
import { createFileRoute, useNavigate } from "@tanstack/react-router";
import { useState } from "react";
import { toast } from "sonner";
import { useQueryClient } from "@tanstack/react-query";
import { db } from "@/integrations/supabase/client";
import { useSettings } from "@/lib/api";
import { DEMO_PASSWORD, DEMO_ROLES } from "@/lib/demo";
import { Site } from "@/components/site";
import { Load } from "@/components/kit";

export const Route = createFileRoute("/demo")({
  ssr: false,
  head: () => ({ meta: [{ title: `Demonstration | ${BRAND}` }] }),
  component: Demo,
});
function Demo() {
  const settings = useSettings();
  const cache = useQueryClient();
  const navigate = useNavigate();
  const [busy, setBusy] = useState("");
  async function enter(email: string, to: string) {
    setBusy(email);
    await db().auth.signOut();
    const { error } = await db().auth.signInWithPassword({ email, password: DEMO_PASSWORD });
    setBusy("");
    if (error) return void toast.error("That demonstration account isn't available right now.");
    cache.clear();
    navigate({ to });
  }
  return (
    <Site>
      <div className="mx-auto max-w-3xl px-4 py-14 sm:px-8">
        <Load q={settings}>
          {(s) =>
            s.environment !== "demo" ? (
              <>
                <h1 className="text-3xl font-semibold">The demonstration is somewhere else</h1>
                <p className="mt-3 text-muted-foreground">
                  This is the live service. Demonstration accounts only work on the separate
                  demonstration site.
                </p>
              </>
            ) : (
              <>
                <h1 className="text-3xl font-semibold">Walk through {BRAND}</h1>
                <p className="mt-3 max-w-xl text-muted-foreground">
                  Pick a role to see what that person sees. Every name, company and number is
                  fictional. No money moves and no email is sent.
                </p>
                <ul className="mt-8 divide-y rounded-xl border bg-card">
                  {DEMO_ROLES.map((r) => (
                    <li key={r.email}>
                      <button
                        disabled={!!busy}
                        onClick={() => enter(r.email, r.to)}
                        className="flex w-full items-center justify-between gap-4 p-5 text-left hover:bg-accent disabled:opacity-60"
                      >
                        <span>
                          <span className="block font-semibold">{r.name}</span>
                          <span className="text-sm text-muted-foreground">{r.about}</span>
                        </span>
                        <span className="shrink-0 text-sm font-medium text-primary">
                          {busy === r.email ? "Opening…" : "Open"}
                        </span>
                      </button>
                    </li>
                  ))}
                </ul>
              </>
            )
          }
        </Load>
      </div>
    </Site>
  );
}
