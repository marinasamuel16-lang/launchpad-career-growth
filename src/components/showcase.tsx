import { useState } from "react";
import type { Module } from "@/lib/api";
import { Check, Field } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";

export type Project = { title: string; summary: string; link: string };
export type Approach = { module_id: string; title: string; approach: string };
export type Showcase = { projects: Project[]; approaches: Approach[] };
const blank = (): Project => ({ title: "", summary: "", link: "" });

export function useShowcase(start?: Showcase) {
  const [projects, setProjects] = useState<Project[]>(
    start?.projects.length ? start.projects : [blank()],
  );
  const [approaches, setApproaches] = useState<Approach[]>(start?.approaches ?? []);
  return { projects, setProjects, approaches, setApproaches };
}
/** What a student has built and how they would teach each module. The same fields serve the application and later edits. */
export function ShowcaseFields({
  modules,
  locked = [],
  s,
}: {
  modules: Module[];
  /** Modules the person already teaches or asked for, which cannot be unticked here. */
  locked?: string[];
  s: ReturnType<typeof useShowcase>;
}) {
  const project = (i: number, change: Partial<Project>) =>
    s.setProjects(s.projects.map((p, n) => (n === i ? { ...p, ...change } : p)));
  const approach = (id: string, change: Partial<Approach>) =>
    s.setApproaches(s.approaches.map((a) => (a.module_id === id ? { ...a, ...change } : a)));
  return (
    <>
      <fieldset className="space-y-4">
        <legend className="font-medium">Projects that show your skill</legend>
        <p className="text-sm text-muted-foreground">
          Class work, clubs, jobs or things you made for yourself. Only LaunchPad sees these, to
          decide on your application. Leave out anything confidential.
        </p>
        {s.projects.map((p, i) => (
          <div key={i} className="space-y-4 rounded-lg border p-4">
            <Field label={`Project ${i + 1} name`}>
              {(a) => (
                <Input
                  {...a}
                  required
                  minLength={3}
                  maxLength={120}
                  value={p.title}
                  onChange={(e) => project(i, { title: e.target.value })}
                />
              )}
            </Field>
            <Field label="What did you do, and what changed because of it?">
              {(a) => (
                <Textarea
                  {...a}
                  required
                  minLength={20}
                  maxLength={1000}
                  rows={3}
                  value={p.summary}
                  onChange={(e) => project(i, { summary: e.target.value })}
                />
              )}
            </Field>
            <Field label="Link (optional)" hint="Starts with https://">
              {(a) => (
                <Input
                  {...a}
                  type="url"
                  pattern="https://.+"
                  maxLength={490}
                  value={p.link}
                  onChange={(e) => project(i, { link: e.target.value })}
                />
              )}
            </Field>
            {s.projects.length > 1 && (
              <Button
                type="button"
                size="sm"
                variant="outline"
                onClick={() => s.setProjects(s.projects.filter((_, n) => n !== i))}
              >
                Remove project {i + 1}
              </Button>
            )}
          </div>
        ))}
        {s.projects.length < 5 && (
          <Button
            type="button"
            variant="outline"
            onClick={() => s.setProjects([...s.projects, blank()])}
          >
            Add another project
          </Button>
        )}
      </fieldset>
      <fieldset className="space-y-4">
        <legend className="font-medium">Skills you would teach</legend>
        <p className="text-sm text-muted-foreground">
          Each lesson starts with a professional's own task or problem. You teach the skill that
          solves it, in your own way, until they can do it again without you.
        </p>
        {modules.map((m) => {
          const a = s.approaches.find((x) => x.module_id === m.id);
          return (
            <div key={m.id} className="space-y-4 rounded-lg border p-4">
              {locked.includes(m.id) ? (
                <p className="font-medium">{m.title}</p>
              ) : (
                <Check
                  checked={!!a}
                  onChange={(v) =>
                    s.setApproaches(
                      v
                        ? [...s.approaches, { module_id: m.id, title: "", approach: "" }]
                        : s.approaches.filter((x) => x.module_id !== m.id),
                    )
                  }
                >
                  {m.title}
                </Check>
              )}
              {a && (
                <>
                  <div className="text-sm">
                    <p className="text-muted-foreground">By the end, the professional can:</p>
                    <ul className="mt-1 list-disc space-y-0.5 pl-5">
                      {m.objectives.map((o) => (
                        <li key={o}>{o}</li>
                      ))}
                    </ul>
                  </div>
                  <Field
                    label="What skill would you teach?"
                    hint="For example: Turning weekly files into a report that refreshes"
                  >
                    {(f) => (
                      <Input
                        {...f}
                        required
                        minLength={5}
                        maxLength={120}
                        value={a.title}
                        onChange={(e) => approach(m.id, { title: e.target.value })}
                      />
                    )}
                  </Field>
                  <Field
                    label="What problems does it solve, and how would you teach it?"
                    hint="Professionals read this when they choose an instructor."
                  >
                    {(f) => (
                      <Textarea
                        {...f}
                        required
                        minLength={40}
                        maxLength={1500}
                        rows={5}
                        value={a.approach}
                        onChange={(e) => approach(m.id, { approach: e.target.value })}
                      />
                    )}
                  </Field>
                </>
              )}
            </div>
          );
        })}
      </fieldset>
    </>
  );
}
export const Projects = ({ items }: { items: Project[] }) => (
  <ul className="space-y-3">
    {items.map((p, i) => (
      <li key={i} className="text-sm">
        <p className="font-medium">{p.title}</p>
        <p className="whitespace-pre-wrap">{p.summary}</p>
        {p.link && (
          <a
            href={p.link}
            target="_blank"
            rel="noopener noreferrer nofollow"
            className="break-all text-primary underline underline-offset-4"
          >
            See the project<span className="sr-only"> {p.title}, opens in a new tab</span>
          </a>
        )}
      </li>
    ))}
  </ul>
);
