import { useState, type FormEvent } from "react";
import { rpc, useAction, type Me } from "@/lib/api";
import { list } from "@/lib/format";
import { Logo } from "@/components/shell";
import { INDUSTRIES, ProfileForm } from "@/components/profile-form";
import { Busy, Field, Panel, Select } from "@/components/kit";
import { Input } from "@/components/ui/input";

export function Onboarding({ me }: { me: Me }) {
  return (
    <main id="main-content" className="mx-auto max-w-3xl px-4 py-10">
      <Logo />
      <h1 className="mt-10 text-3xl font-semibold">Set up your profile</h1>
      <p className="mb-8 mt-2 text-muted-foreground">
        {me.kind === "eic"
          ? "Professionals see this when they choose an instructor or receive a conversation request."
          : "Your name and role appear to people you book or talk with. You decide later whether to offer career conversations."}
      </p>
      <Panel>
        <ProfileForm me={me} button="Save and continue" after={() => rpc("finish_onboarding")} />
      </Panel>
    </main>
  );
}
export function CreateCompany() {
  const save = useAction(
    (f: Record<string, string>) =>
      rpc("create_organization", {
        p_name: f.name,
        p_industry: f.industry,
        p_software: list(f.software),
      }),
    "Your workspace is created and waiting for approval.",
  );
  const submit = (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    save.mutate(Object.fromEntries(new FormData(e.currentTarget)) as Record<string, string>);
  };
  return (
    <form onSubmit={submit} className="grid gap-5 sm:grid-cols-2">
      <Field label="Company name">
        {(p) => <Input {...p} name="name" required minLength={2} maxLength={160} />}
      </Field>
      <Field label="Industry">
        {(p) => (
          <Select {...p} name="industry" defaultValue="">
            <option value="">Choose one</option>
            {INDUSTRIES.map((o) => (
              <option key={o}>{o}</option>
            ))}
          </Select>
        )}
      </Field>
      <Field
        label="Software your company has approved"
        hint="Separate with commas. Employees choose from this list when they book."
        className="sm:col-span-2"
      >
        {(p) => (
          <Input
            {...p}
            name="software"
            placeholder="Microsoft Copilot, Excel for Microsoft 365"
            maxLength={500}
          />
        )}
      </Field>
      <div>
        <Busy type="submit" busy={save.isPending}>
          Create workspace
        </Busy>
      </div>
    </form>
  );
}
