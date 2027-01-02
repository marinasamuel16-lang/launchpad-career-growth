import { BRAND } from "@/lib/brand";
import { createFileRoute, notFound } from "@tanstack/react-router";
import { LEGAL, TERMS_VERSION } from "@/lib/legal";
import { Site } from "@/components/site";

export const Route = createFileRoute("/legal/$doc")({
  loader: ({ params }) => {
    if (!Object.hasOwn(LEGAL, params.doc)) throw notFound();
    return LEGAL[params.doc];
  },
  head: ({ loaderData }) => ({
    meta: [{ title: `${loaderData?.title ?? "Legal"} | ${BRAND}` }],
  }),
  component: function Legal() {
    const d = Route.useLoaderData();
    return (
      <Site>
        <article className="mx-auto max-w-2xl px-4 py-14">
          <h1 className="text-3xl font-semibold">{d.title}</h1>
          <p className="mt-3 text-lg text-muted-foreground">{d.intro}</p>
          <p className="mt-6 rounded-lg bg-caution-soft px-4 py-3 text-sm text-caution">
            Draft {TERMS_VERSION}. This is a placeholder for review by a lawyer and is not yet a
            binding agreement.
          </p>
          {d.sections.map(([t, x]) => (
            <section key={t} className="mt-8">
              <h2 className="text-lg font-semibold">{t}</h2>
              <p className="mt-1.5 text-muted-foreground">{x}</p>
            </section>
          ))}
        </article>
      </Site>
    );
  },
});
