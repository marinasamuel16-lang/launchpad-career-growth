import type { FormEvent, ReactNode } from "react";
import { rpc, useAction } from "@/lib/api";
import { Busy, Field, Modal } from "@/components/kit";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";

export type Values = Record<string, string>;
export const values = (e: FormEvent<HTMLFormElement>) => {
  e.preventDefault();
  return Object.fromEntries(new FormData(e.currentTarget)) as Values;
};
export function FormBox({
  onSubmit,
  busy,
  button,
  onClose,
  danger,
  children,
  disabled,
}: {
  onSubmit: (f: Values) => void;
  busy: boolean;
  button: string;
  onClose: () => void;
  danger?: boolean;
  disabled?: boolean;
  children?: ReactNode;
}) {
  return (
    <form className="space-y-5" onSubmit={(e) => onSubmit(values(e))}>
      {children}
      <div className="flex justify-end gap-2">
        <Button type="button" variant="outline" onClick={onClose}>
          Back
        </Button>
        <Busy
          type="submit"
          busy={busy}
          disabled={disabled}
          variant={danger ? "destructive" : "default"}
        >
          {button}
        </Busy>
      </div>
    </form>
  );
}
/** A dialog whose form calls one database function. */
export function FormModal({
  title,
  note,
  button,
  danger,
  run,
  done = "Saved.",
  onClose,
  children,
}: {
  title: string;
  note?: ReactNode;
  button: string;
  danger?: boolean;
  run: (f: Values) => Promise<unknown>;
  done?: string;
  onClose: () => void;
  children?: ReactNode;
}) {
  const act = useAction(run, done, onClose);
  return (
    <Modal open onClose={onClose} title={title} note={note}>
      <FormBox
        onSubmit={(f) => act.mutate(f)}
        busy={act.isPending}
        button={button}
        danger={danger}
        onClose={onClose}
      >
        {children}
      </FormBox>
    </Modal>
  );
}
export function PrepDialog({ booking, onClose }: { booking: string | null; onClose: () => void }) {
  const save = useAction(
    (f: Record<string, string>) =>
      rpc("log_preparation", { p_booking: booking, p_minutes: Number(f.minutes), p_note: f.note }),
    "Preparation logged for approval.",
    onClose,
  );
  return (
    <Modal open onClose={onClose} title="Log preparation time">
      <FormBox
        onSubmit={(f) => save.mutate(f)}
        busy={save.isPending}
        button="Log time"
        onClose={onClose}
      >
        <Field label="Minutes">
          {(p) => <Input {...p} name="minutes" type="number" min={5} max={240} step={5} required />}
        </Field>
        <Field label="What did you prepare?">
          {(p) => <Textarea {...p} name="note" required minLength={5} maxLength={500} rows={3} />}
        </Field>
      </FormBox>
    </Modal>
  );
}
