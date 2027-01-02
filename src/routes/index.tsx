import { BRAND } from "@/lib/brand";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useState, type FormEvent } from "react";
import { ArrowLeft, ArrowRight } from "lucide-react";
import { db } from "@/integrations/supabase/client";
import { rows, rpc, useAction, type Module, type Settings } from "@/lib/api";
import { STEPS } from "@/lib/model";
import { money } from "@/lib/format";
import { Site } from "@/components/site";
import { Busy, Field, Select } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";

type Package = { id: string; name: string; price_cents: number; credits: number };
export const Route = createFileRoute("/")({
  // Prices and modules are managed by LaunchPad, so the page reads them rather than repeating them.
  loader: async () => {
    try {
      const [packages, modules, settings] = await Promise.all([
        rows<Package[]>(
          db()
            .from("credit_packages")
            .select("id,name,price_cents,credits")
            .eq("active", true)
            .order("sort"),
        ),
        rows<Module[]>(db().from("modules").select("*").eq("status", "published").order("sort")),
        rpc<Settings>("public_settings"),
      ]);
      return { packages, modules, settings };
    } catch {
      return { packages: [] as Package[], modules: [] as Module[], settings: null };
    }
  },
  component: Landing,
});

const Section = ({
  id,
  title,
  intro,
  children,
}: {
  id?: string;
  title: string;
  intro?: string;
  children: React.ReactNode;
}) => (
  <section id={id} className="scroll-mt-16 border-t">
    <div className="mx-auto max-w-6xl px-4 py-16 sm:px-8 sm:py-24">
      <h2 className="max-w-2xl text-3xl font-semibold leading-tight sm:text-4xl">{title}</h2>
      {intro && <p className="mt-4 max-w-2xl text-lg text-muted-foreground">{intro}</p>}
      <div className="mt-10">{children}</div>
    </div>
  </section>
);
const Points = ({ items }: { items: [string, string][] }) => (
  <dl className="divide-y border-y">
    {items.map(([t, d]) => (
      <div key={t} className="grid gap-1 py-5 sm:grid-cols-[15rem_1fr] sm:gap-8">
        <dt className="font-semibold">{t}</dt>
        <dd className="text-muted-foreground">{d}</dd>
      </div>
    ))}
  </dl>
);

function HeroFigure() {
  const Card = ({ who, role }: { who: string; role: string }) => (
    <div className="rounded-lg bg-white p-4 text-foreground">
      <p className="font-semibold">{who}</p>
      <p className="text-sm text-muted-foreground">{role}</p>
    </div>
  );
  const Lane = ({ flip, title, text }: { flip?: boolean; title: string; text: string }) => (
    <div className="flex items-center gap-3 border-l-2 border-white/25 py-1 pl-4">
      {flip ? (
        <ArrowLeft aria-hidden className="size-5 shrink-0 text-white/70" />
      ) : (
        <ArrowRight aria-hidden className="size-5 shrink-0 text-white/70" />
      )}
      <p>
        <span className="block font-medium">{title}</span>
        <span className="text-sm text-white/70">{text}</span>
      </p>
    </div>
  );
  return (
    <figure className="rounded-xl border border-white/15 bg-white/6 p-5 sm:p-7">
      <Card who="Maya, biomedical engineering student" role="Good at solving problems with AI" />
      <div className="my-5 space-y-5">
        <Lane
          title="Solves Daniel's problem and teaches how"
          text="A 60-minute session, paid with company credits"
        />
        <Lane
          flip
          title="Offers a 30-minute career conversation"
          text="Voluntary, with Maya or any other student"
        />
      </div>
      <Card
        who="Daniel, VP of Medical Device R&D"
        role="Spends every Friday rewriting notes into an update"
      />
      <figcaption className="mt-4 text-sm text-white/60">Example with fictional people.</figcaption>
    </figure>
  );
}

function Landing() {
  const { packages, modules, settings } = Route.useLoaderData();
  return (
    <Site>
      <section className="bg-ink text-white">
        <div className="mx-auto grid max-w-6xl items-center gap-12 px-4 py-16 sm:px-8 sm:py-24 lg:grid-cols-[1.15fr_1fr] lg:gap-16">
          <div>
            <h1 className="text-[2.75rem] font-semibold leading-[1.02] tracking-[-0.035em] sm:text-7xl">
              Expertise has no seniority.
            </h1>
            <p className="mt-6 max-w-xl text-lg leading-relaxed text-white/80">
              {BRAND} connects experienced professionals with digitally skilled early-career talent
              through personalized workplace learning and meaningful career connections.
            </p>
            <div className="mt-8 flex flex-wrap gap-3">
              <Button asChild size="lg" className="bg-white text-ink hover:bg-white/90">
                <a href="#contact">Request a corporate pilot</a>
              </Button>
              <Button
                asChild
                size="lg"
                variant="outline"
                className="border-white/40 bg-transparent text-white hover:bg-white/10 hover:text-white"
              >
                <Link to="/auth" search={{ mode: "signup", as: "eic" }}>
                  Apply to solve problems
                </Link>
              </Button>
            </div>
          </div>
          <HeroFigure />
        </div>
      </section>

      <Section
        title="For companies: digital problems solved, and the know-how kept"
        intro="Your people bring what slows them down. Someone who uses these tools every day solves it, then teaches them how, so they can do it again."
      >
        <Points
          items={[
            [
              "Prepaid credits",
              "Buy one balance for the whole team, decide who can use it, and see every credit bought, held and spent.",
            ],
            [
              "Real problems, not courses",
              "Every session starts from something an employee finds slow or frustrating. It closes when they say it is solved and that they could do it again.",
            ],
            [
              "Your digital limits come first",
              "Which tools, AI and automation you allow is settled in our agreement, before any credits are added. Every solution is designed to fit.",
            ],
            [
              "Reports without surveillance",
              "See who takes part, and how many problems were solved overall. Individual opinions stay anonymous.",
            ],
          ]}
        />
      </Section>

      <Section id="how" title="How the exchange works">
        <ol className="grid gap-8 md:grid-cols-2 lg:grid-cols-4">
          {STEPS.map(([t, d], i) => (
            <li key={t} className="border-t-2 border-primary pt-4">
              <span className="tnum text-sm font-medium text-primary">Step {i + 1}</span>
              <p className="mt-1 text-lg font-semibold">{t}</p>
              <p className="mt-1.5 text-muted-foreground">{d}</p>
            </li>
          ))}
        </ol>
      </Section>

      <Section
        id="modules"
        title="What our students solve"
        intro="We are starting with two areas of expertise. If your problem does not fit either one, describe it and we will look for the right student."
      >
        {modules.length === 0 ? (
          <p className="text-muted-foreground">
            The list could not be loaded. Please refresh the page.
          </p>
        ) : (
          <div className="grid gap-6 lg:grid-cols-2">
            {modules.map((m) => (
              <article key={m.id} className="rounded-xl border bg-card p-6 sm:p-8">
                <h3 className="text-2xl font-semibold leading-tight">{m.title}</h3>
                <p className="tnum mt-2 text-sm text-muted-foreground">
                  {m.duration_minutes} minutes, {m.credits} credits.
                </p>
                <p className="mt-4">{m.summary}</p>
                <p className="mt-5 border-t pt-5 font-medium">Problems like</p>
                <ul className="mt-3 space-y-2 text-[0.95rem]">
                  {m.objectives.map((o) => (
                    <li key={o} className="flex gap-3">
                      <span aria-hidden className="mt-2.5 h-px w-3 shrink-0 bg-primary" />
                      {o}
                    </li>
                  ))}
                </ul>
              </article>
            ))}
          </div>
        )}
      </Section>

      <Section
        title="Fictional data only, by design"
        intro={`The student solves the problem on made-up data with the same shape, and your employee applies it to the real work. ${BRAND} is built so that confidential information has no place to go.`}
      >
        <Points
          items={[
            ["No uploads", `There is no way to send a company file through ${BRAND}.`],
            [
              "No access or screen sharing",
              "Employees never share their screen or give anyone access to company systems. Only the student shows a screen.",
            ],
            ["No recordings", "Sessions are not recorded or transcribed."],
            [
              "Confirmed every time",
              "Both people confirm the data-sharing rules for each session, and either one can stop it and report a concern.",
            ],
          ]}
        />
        <p className="mt-6 max-w-2xl text-sm text-muted-foreground">
          These rules reduce risk. They do not replace your own confidentiality terms, vendor review
          or security requirements.
        </p>
      </Section>

      <Section
        id="pilot"
        title="Start with a pilot"
        intro="We invoice your company and add the credits to your workspace. There is no subscription."
      >
        <div className="overflow-hidden rounded-xl border bg-card">
          {packages.length === 0 && (
            <p className="p-6 text-muted-foreground">
              Package prices could not be loaded. Please refresh the page or ask us below.
            </p>
          )}
          {packages.map((p, i) => (
            <div
              key={p.id}
              className={
                "tnum grid items-baseline gap-1 border-b p-6 last:border-0 sm:grid-cols-[1.4fr_1fr_1fr_auto] sm:gap-6 " +
                (i === 0 ? "bg-accent" : "")
              }
            >
              <h3 className="text-lg font-semibold">{p.name}</h3>
              <p className="text-2xl font-semibold">{money(p.price_cents, true)}</p>
              <p className="text-muted-foreground">
                {p.credits} credits, {p.credits / 2} hours of sessions
              </p>
              <a
                href="#contact"
                className="font-medium text-primary underline-offset-4 hover:underline"
              >
                Ask about this<span className="sr-only">: {p.name}</span>
              </a>
            </div>
          ))}
        </div>
      </Section>

      <Section
        id="teach"
        title="For students and early-career talent"
        intro="You solve digital problems that slow experienced people down. Show them how you did it, get paid, and meet the people you hope to work with."
      >
        <Points
          items={[
            [
              "Time to connect",
              "Every session starts with time to get to know the professional you are working with.",
            ],
            [
              "Paid sessions",
              `${settings ? `You earn ${money(settings.instructor_rate_cents, true)} for each hour of sessions.` : "You are paid for each hour of sessions."} Required preparation is logged and approved separately.`,
            ],
            [
              "Your way of working",
              "There is no script. You choose the problems you can solve and the approach, within the company's limits. First we review your resume and projects, and you pass a test and a scored practice session.",
            ],
            [
              "A professional network",
              "Request career conversations with professionals who have chosen to offer them, whether or not you have worked with them.",
            ],
          ]}
        />
        <div className="mt-8 flex flex-wrap gap-3">
          <Button asChild size="lg">
            <Link to="/auth" search={{ mode: "signup", as: "eic" }}>
              Apply to solve problems
            </Link>
          </Button>
          <Button asChild size="lg" variant="outline">
            <Link to="/auth" search={{ mode: "signup", as: "professional" }}>
              Register as a professional
            </Link>
          </Button>
        </div>
      </Section>

      <Section title="Questions companies ask">
        <div className="divide-y border-y">
          {[
            [
              "Who are the students?",
              "University students and early-career professionals. LaunchPad reviews each person's resume and projects. They must then pass a test and a scored practice session in every area they work in.",
            ],
            [
              "What if we don't allow AI or automation?",
              "Then the solution won't use them. Most problems can be solved another way with the tools you do allow. Some can't, and the student will say so before accepting.",
            ],
            [
              "What happens if someone cancels?",
              `Cancelling is free until ${settings?.cancel_free_hours ?? 24} hours before the session. After that, part of the credits are used because the student has set the time aside.`,
            ],
            [
              "Can we ask for something not on the list?",
              "Yes. Employees can describe any digital problem, without confidential detail. We read it and look for the right student.",
            ],
            [
              "Do our employees have to become mentors?",
              "No. Career conversations are entirely optional, free, and separate from paid sessions.",
            ],
            [
              "Where do sessions take place?",
              `On a video meeting link that suits your company's policy. ${BRAND} does not host or record video.`,
            ],
          ].map(([q, a]) => (
            <details key={q} className="group py-5">
              <summary className="flex min-h-11 cursor-pointer list-none items-center justify-between gap-4 text-lg font-medium [&::-webkit-details-marker]:hidden">
                {q}
                <span
                  aria-hidden
                  className="text-2xl font-normal text-primary group-open:rotate-45"
                >
                  +
                </span>
              </summary>
              <p className="mt-2 max-w-3xl text-muted-foreground">{a}</p>
            </details>
          ))}
        </div>
      </Section>

      <section id="contact" className="scroll-mt-16 bg-ink text-white">
        <div className="mx-auto grid max-w-6xl gap-10 px-4 py-16 sm:px-8 sm:py-24 lg:grid-cols-2 lg:gap-16">
          <div>
            <h2 className="text-3xl font-semibold leading-tight sm:text-4xl">
              Request a corporate pilot
            </h2>
            <p className="mt-4 max-w-md text-lg text-white/80">
              Tell us about your team. We will reply by email to arrange a walk-through.
            </p>
          </div>
          <DemoRequest />
        </div>
      </section>
    </Site>
  );
}

function DemoRequest() {
  const [sent, setSent] = useState(false);
  const send = useAction(
    (f: Record<string, string>) =>
      rpc("submit_demo_request", {
        p_name: f.name,
        p_email: f.email,
        p_company: f.company,
        p_role: f.role,
        p_size: f.size,
        p_message: f.message,
        p_website: f.website,
      }),
    undefined,
    () => setSent(true),
  );
  if (sent)
    return (
      <div role="status" className="rounded-xl bg-card p-8 text-foreground">
        <p className="text-xl font-semibold">Thank you. Your request is in.</p>
        <p className="mt-2 text-muted-foreground">
          We will reply to the email address you gave us.
        </p>
      </div>
    );
  const submit = (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    send.mutate(Object.fromEntries(new FormData(e.currentTarget)) as Record<string, string>);
  };
  return (
    <form
      onSubmit={submit}
      className="grid gap-4 rounded-xl bg-card p-6 text-foreground sm:grid-cols-2 sm:p-8"
    >
      <Field label="Your name">
        {(p) => (
          <Input {...p} name="name" required minLength={2} maxLength={120} autoComplete="name" />
        )}
      </Field>
      <Field label="Work email">
        {(p) => (
          <Input {...p} name="email" type="email" required maxLength={254} autoComplete="email" />
        )}
      </Field>
      <Field label="Company">
        {(p) => (
          <Input
            {...p}
            name="company"
            required
            minLength={2}
            maxLength={160}
            autoComplete="organization"
          />
        )}
      </Field>
      <Field label="Your role">
        {(p) => <Input {...p} name="role" maxLength={120} autoComplete="organization-title" />}
      </Field>
      <Field label="People you would include" className="sm:col-span-2">
        {(p) => (
          <Select {...p} name="size" defaultValue="">
            <option value="">Not sure yet</option>
            <option>Up to 10</option>
            <option>11 to 25</option>
            <option>26 to 100</option>
            <option>More than 100</option>
          </Select>
        )}
      </Field>
      <Field
        label="What would you like your team to learn?"
        hint="Please leave out confidential information."
        className="sm:col-span-2"
      >
        {(p) => <Textarea {...p} name="message" rows={3} maxLength={1500} />}
      </Field>
      <div aria-hidden className="absolute -left-[9999px]">
        <label>
          Website
          <input name="website" tabIndex={-1} autoComplete="off" />
        </label>
      </div>
      <Busy type="submit" size="lg" busy={send.isPending} className="sm:col-span-2">
        Send request
      </Busy>
    </form>
  );
}
