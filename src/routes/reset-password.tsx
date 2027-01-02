import { BRAND } from "@/lib/brand";
import { createFileRoute, useNavigate } from "@tanstack/react-router";
import { useState, type FormEvent } from "react";
import { toast } from "sonner";
import { db } from "@/integrations/supabase/client";
import { useSession } from "@/hooks/use-session";
import { isPasswordBreached, BREACHED_PASSWORD_MESSAGE } from "@/lib/pwned";
import { Site } from "@/components/site";
import { Busy, Field } from "@/components/kit";
import { Input } from "@/components/ui/input";

export const Route = createFileRoute("/reset-password")({
  head: () => ({ meta: [{ title: `New password | ${BRAND}` }] }),
  component: Reset,
});
function Reset() {
  const session = useSession();
  const navigate = useNavigate();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const password = String(new FormData(e.currentTarget).get("password"));
    setBusy(true);
    setError("");
    if (await isPasswordBreached(password)) {
      setBusy(false);
      return setError(BREACHED_PASSWORD_MESSAGE);
    }
    const { error: err } = await db().auth.updateUser({ password });
    setBusy(false);
    if (err) return setError("We couldn't change the password. Ask for a new link and try again.");
    toast.success("Your password is changed.");
    navigate({ to: "/app" });
  }
  return (
    <Site>
      <div className="mx-auto max-w-md px-4 py-14">
        <h1 className="text-3xl font-semibold">Choose a new password</h1>
        {session === null ? (
          <p className="mt-4 text-muted-foreground">
            This link has expired or was already used. Ask for a new one from the sign-in page.
          </p>
        ) : (
          <form onSubmit={submit} className="mt-8 space-y-5">
            <Field label="New password" hint="At least 10 characters." error={error}>
              {(p) => (
                <Input
                  {...p}
                  name="password"
                  type="password"
                  required
                  minLength={10}
                  autoComplete="new-password"
                />
              )}
            </Field>
            <Busy type="submit" size="lg" className="w-full" busy={busy}>
              Save password
            </Busy>
          </form>
        )}
      </div>
    </Site>
  );
}
