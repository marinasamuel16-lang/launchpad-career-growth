import { BRAND } from "@/lib/brand";
import { createFileRoute, Link, useNavigate } from "@tanstack/react-router";
import { useEffect, useState, type FormEvent } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { db } from "@/integrations/supabase/client";
import { rpc, type Settings } from "@/lib/api";
import { useSession } from "@/hooks/use-session";
import { isPasswordBreached, BREACHED_PASSWORD_MESSAGE } from "@/lib/pwned";
import { localZone } from "@/lib/format";
import { TERMS_VERSION } from "@/lib/legal";
import { Site } from "@/components/site";
import { Busy, Check, Field } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { cn } from "@/lib/utils";

type Search = { mode?: "signup" | "reset"; as?: "eic" | "professional"; next?: string };
/** Only paths on this site: never "//other.site" or a full address. */
const safe = (n: unknown) => (typeof n === "string" && /^\/[a-z]/i.test(n) ? n : undefined);
export const Route = createFileRoute("/auth")({
  validateSearch: (s: Record<string, unknown>): Search => ({
    mode: s.mode === "signup" || s.mode === "reset" ? s.mode : undefined,
    as: s.as === "eic" || s.as === "professional" ? s.as : undefined,
    next: safe(s.next),
  }),
  head: () => ({ meta: [{ title: `Sign in | ${BRAND}` }] }),
  component: Auth,
});

function Auth() {
  const { mode, as, next } = Route.useSearch();
  const session = useSession();
  const navigate = useNavigate();
  const cache = useQueryClient();
  const [kind, setKind] = useState<"eic" | "professional" | undefined>(as);
  const [agreed, setAgreed] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const signup = mode === "signup",
    reset = mode === "reset";
  useEffect(() => {
    setError("");
    setNotice("");
  }, [mode]);
  useEffect(() => {
    if (!session) return;
    cache.removeQueries({ queryKey: ["whoami"] });
    navigate({ href: next ?? "/app", replace: true });
  }, [session, next, navigate, cache]);

  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget),
      email = String(f.get("email")).trim(),
      password = String(f.get("password") ?? "");
    setError("");
    setNotice("");
    const { environment } = await rpc<Settings>("public_settings").catch(() => ({
      environment: "",
    }));
    if (environment === "demo" && !email.endsWith("@demo.launchpad.example"))
      return setError(
        "This is the demonstration. Only its fictional people can sign in, from the demonstration page.",
      );
    if (signup && !kind) return setError(`Choose how you will use ${BRAND}.`);
    if (signup && !agreed) return setError("Please accept the terms to create an account.");
    setBusy(true);
    try {
      if (reset) {
        await db().auth.resetPasswordForEmail(email, {
          redirectTo: `${location.origin}/reset-password`,
        });
        return setNotice(
          "If that address has an account, a link to set a new password is on its way.",
        );
      }
      if (signup) {
        if (await isPasswordBreached(password)) return setError(BREACHED_PASSWORD_MESSAGE);
        const { data, error: err } = await db().auth.signUp({
          email,
          password,
          options: {
            data: {
              full_name: String(f.get("name")).trim(),
              kind,
              timezone: localZone(),
              terms_version: TERMS_VERSION,
            },
            emailRedirectTo: `${location.origin}${next ?? "/app"}`,
          },
        });
        if (err)
          return setError(
            /already/i.test(err.message)
              ? "That email already has an account. Sign in instead."
              : /password/i.test(err.message)
                ? "Use a longer password, with at least 10 characters."
                : "We couldn't create the account. Please try again.",
          );
        if (!data.session) setNotice("Check your email and open the confirmation link to finish.");
      } else {
        const { error: err } = await db().auth.signInWithPassword({ email, password });
        if (err)
          setError(
            /confirm/i.test(err.message)
              ? "Please confirm your email address first. Check your inbox for the link."
              : "That email and password don't match an account.",
          );
      }
    } catch {
      setError("We couldn't reach LaunchPad. Check your connection and try again.");
    } finally {
      setBusy(false);
    }
  }
  const google = () =>
    db().auth.signInWithOAuth({
      provider: "google",
      options: { redirectTo: `${location.origin}${next ?? "/app"}` },
    });

  return (
    <Site>
      <div className="mx-auto max-w-md px-4 py-14">
        <h1 className="text-3xl font-semibold">
          {signup ? "Create your account" : reset ? "Reset your password" : "Sign in"}
        </h1>
        <form onSubmit={submit} className="mt-8 space-y-5">
          {signup && (
            <fieldset>
              <legend className="mb-2 text-sm font-medium">How will you use {BRAND}?</legend>
              <div className="grid gap-2">
                {(
                  [
                    [
                      "professional",
                      "Experienced professional",
                      "Learn through your company, or set up a company workspace",
                    ],
                    [
                      "eic",
                      "Student or early-career",
                      "Solve digital problems and meet professionals",
                    ],
                  ] as const
                ).map(([v, t, d]) => (
                  <label
                    key={v}
                    className={cn(
                      "flex cursor-pointer gap-3 rounded-lg border bg-card p-4 has-[:focus-visible]:outline-3 has-[:focus-visible]:outline-ring",
                      kind === v && "border-primary bg-accent",
                    )}
                  >
                    <input
                      type="radio"
                      name="kind"
                      value={v}
                      checked={kind === v}
                      onChange={() => setKind(v)}
                      className="mt-1 size-4 accent-primary"
                    />
                    <span>
                      <span className="block font-medium">{t}</span>
                      <span className="text-sm text-muted-foreground">{d}</span>
                    </span>
                  </label>
                ))}
              </div>
            </fieldset>
          )}
          {signup && (
            <Field label="Full name">
              {(p) => (
                <Input
                  {...p}
                  name="name"
                  required
                  minLength={2}
                  maxLength={120}
                  autoComplete="name"
                />
              )}
            </Field>
          )}
          <Field label="Email">
            {(p) => <Input {...p} name="email" type="email" required autoComplete="email" />}
          </Field>
          {!reset && (
            <Field label="Password" hint={signup ? "At least 10 characters." : undefined}>
              {(p) => (
                <Input
                  {...p}
                  name="password"
                  type="password"
                  required
                  minLength={signup ? 10 : 1}
                  autoComplete={signup ? "new-password" : "current-password"}
                />
              )}
            </Field>
          )}
          {signup && (
            <Check checked={agreed} onChange={setAgreed}>
              I accept the{" "}
              <Link
                to="/legal/$doc"
                params={{ doc: "terms" }}
                target="_blank"
                className="text-primary underline"
              >
                terms
              </Link>{" "}
              and{" "}
              <Link
                to="/legal/$doc"
                params={{ doc: "privacy" }}
                target="_blank"
                className="text-primary underline"
              >
                privacy policy
              </Link>
              , and I am 18 or older.
            </Check>
          )}
          {error && (
            <p
              role="alert"
              className="rounded-md bg-danger-soft px-4 py-3 text-sm text-destructive"
            >
              {error}
            </p>
          )}
          {notice && (
            <p
              role="status"
              className="rounded-md bg-positive-soft px-4 py-3 text-sm text-positive"
            >
              {notice}
            </p>
          )}
          <Busy type="submit" size="lg" className="w-full" busy={busy}>
            {signup ? "Create account" : reset ? "Send link" : "Sign in"}
          </Busy>
          {!reset && !signup && import.meta.env.VITE_GOOGLE_SIGNIN === "true" && (
            <Button type="button" variant="outline" size="lg" className="w-full" onClick={google}>
              Continue with Google
            </Button>
          )}
        </form>
        <div className="mt-6 flex flex-wrap justify-between gap-3 text-sm">
          {signup || reset ? (
            <Link
              to="/auth"
              search={{ next }}
              className="text-primary underline-offset-4 hover:underline"
            >
              I already have an account
            </Link>
          ) : (
            <Link
              to="/auth"
              search={{ mode: "signup", next }}
              className="text-primary underline-offset-4 hover:underline"
            >
              Create an account
            </Link>
          )}
          {!signup && !reset && (
            <Link
              to="/auth"
              search={{ mode: "reset" }}
              className="text-primary underline-offset-4 hover:underline"
            >
              Forgot password?
            </Link>
          )}
        </div>
      </div>
    </Site>
  );
}
