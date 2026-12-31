import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { rpc, useAction, useModules, type Module } from "@/lib/api";
import { list } from "@/lib/format";
import { Materials } from "@/components/curriculum";
import { FormModal } from "@/components/forms";
import { Busy, Field, Load, Page, Panel, Select, Status } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
export const Route = createFileRoute("/_member/admin/modules")({ component: Modules });
function Modules() {
  const q = useModules();
  const [edit, setEdit] = useState<Module | "new" | null>(null);
  const [show, setShow] = useState("");
  const [file, setFile] = useState<File | null>(null);
  const load = useAction(
    async () => {
      let p: unknown;
      try {
        p = JSON.parse(await file!.text());
      } catch {
        throw new Error(
          "That file isn't a curriculum package. Choose the .json file made by the packaging script.",
        );
      }
      return rpc<{ version: string; materials: number; questions: number }>(
        "admin_import_curriculum",
        { p },
      );
    },
    (r) => {
      const x = r as { version: string; materials: number; questions: number };
      return `Version ${x.version} is live: ${x.materials} materials, ${x.questions} questions.`;
    },
    () => setFile(null),
  );
  return (
    <Page
      title="Expertise areas"
      intro="Edit what people see in the catalog and load new curriculum versions."
      action={<Button onClick={() => setEdit("new")}>Add an area</Button>}
    >
      <Load q={q}>
        {(ms) => (
          <>
            {ms.map((m) => {
              const v = m.module_versions?.find((x) => x.is_current);
              return (
                <Panel
                  key={m.id}
                  title={m.title}
                  note={`${m.duration_minutes} minutes, ${m.credits} credits. Reference ${v?.version ?? "not loaded"}, ${m.module_versions?.length ?? 0} versions kept.`}
                  action={<Status s={m.status} />}
                >
                  <p>{m.summary}</p>
                  <div className="mt-5 flex flex-wrap gap-2">
                    <Button variant="outline" onClick={() => setEdit(m)}>
                      Edit<span className="sr-only"> {m.title}</span>
                    </Button>
                    {v && (
                      <Button
                        variant="outline"
                        aria-expanded={show === v.id}
                        onClick={() => setShow(show === v.id ? "" : v.id)}
                      >
                        {show === v.id ? "Hide materials" : "See materials"}
                      </Button>
                    )}
                  </div>
                  {v && show === v.id && (
                    <div className="mt-4">
                      <Materials version={v.id} />
                    </div>
                  )}
                </Panel>
              );
            })}
          </>
        )}
      </Load>
      <Panel
        title="Load a curriculum package"
        note="The new version applies to sessions booked from now on. Earlier sessions keep the version they were booked with."
      >
        <div className="flex flex-wrap items-end gap-3">
          <Field label="Package file (.json)">
            {(p) => (
              <Input
                {...p}
                type="file"
                accept="application/json,.json"
                onChange={(e) => setFile(e.target.files?.[0] ?? null)}
              />
            )}
          </Field>
          <Busy busy={load.isPending} disabled={!file} onClick={() => load.mutate()}>
            Load package
          </Busy>
        </div>
      </Panel>
      {edit && <Edit m={edit === "new" ? null : edit} onClose={() => setEdit(null)} />}
    </Page>
  );
}
function Edit({ m, onClose }: { m: Module | null; onClose: () => void }) {
  const lines = (s: string) =>
    s
      .split("\n")
      .map((x) => x.trim())
      .filter(Boolean);
  return (
    <FormModal
      title={m ? "Edit area" : "Add an area"}
      note={m ? undefined : "It starts as a draft that only you can see."}
      button="Save area"
      onClose={onClose}
      run={(f) =>
        rpc("admin_save_module", {
          p_id: m?.id ?? null,
          p: {
            slug: f.slug,
            title: f.title,
            summary: f.summary,
            audience: f.audience,
            duration_minutes: Number(f.minutes),
            credits: Number(f.credits),
            skill_level: f.level,
            objectives: lines(f.objectives),
            software_options: list(f.software),
            status: f.status,
          },
        })
      }
    >
      <Field label="Title">
        {(p) => (
          <Input
            {...p}
            name="title"
            defaultValue={m?.title}
            required
            minLength={3}
            maxLength={160}
          />
        )}
      </Field>
      {!m && (
        <Field
          label="Web address"
          hint="Lowercase letters, numbers and hyphens. It can't be changed later."
        >
          {(p) => <Input {...p} name="slug" pattern="[a-z0-9\-]{3,80}" required />}
        </Field>
      )}
      <Field label="Summary">
        {(p) => <Textarea {...p} name="summary" defaultValue={m?.summary} rows={3} required />}
      </Field>
      <Field label="Who it is for">
        {(p) => <Input {...p} name="audience" defaultValue={m?.audience} />}
      </Field>
      <div className="grid grid-cols-2 gap-4">
        <Field label="Minutes">
          {(p) => (
            <Input
              {...p}
              name="minutes"
              type="number"
              min={30}
              max={480}
              step={30}
              defaultValue={m?.duration_minutes ?? 60}
              required
            />
          )}
        </Field>
        <Field label="Credits">
          {(p) => (
            <Input
              {...p}
              name="credits"
              type="number"
              min={1}
              max={32}
              defaultValue={m?.credits ?? 2}
              required
            />
          )}
        </Field>
      </div>
      <Field label="Level">
        {(p) => (
          <Input {...p} name="level" defaultValue={m?.skill_level ?? "Beginner to intermediate"} />
        )}
      </Field>
      <Field label="Problems like these" hint="One per line.">
        {(p) => (
          <Textarea {...p} name="objectives" defaultValue={m?.objectives.join("\n")} rows={6} />
        )}
      </Field>
      <Field label="Software" hint="Separate with commas.">
        {(p) => <Input {...p} name="software" defaultValue={m?.software_options.join(", ")} />}
      </Field>
      {m && (
        <Field label="Status">
          {(p) => (
            <Select {...p} name="status" defaultValue={m.status}>
              <option value="draft">Draft</option>
              <option value="published">Published</option>
              <option value="retired">Retired</option>
            </Select>
          )}
        </Field>
      )}
    </FormModal>
  );
}
