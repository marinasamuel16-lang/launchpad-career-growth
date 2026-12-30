import { useId, type ReactNode, type SelectHTMLAttributes } from "react";
import { cn } from "@/lib/utils";
import { label as say } from "@/lib/format";
import { Label } from "@/components/ui/label";
import { Checkbox } from "@/components/ui/checkbox";
import { Button, type ButtonProps } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";

export function Page({
  title,
  intro,
  action,
  children,
}: {
  title: string;
  intro?: ReactNode;
  action?: ReactNode;
  children: ReactNode;
}) {
  return (
    <div className="mx-auto w-full max-w-6xl px-4 py-8 sm:px-8 sm:py-10">
      <header className="mb-8 flex flex-wrap items-end justify-between gap-4">
        <div className="min-w-0">
          <h1 className="text-[1.75rem] font-semibold leading-tight">{title}</h1>
          {intro && <p className="mt-1.5 max-w-2xl text-muted-foreground">{intro}</p>}
        </div>
        {action && <div className="flex flex-wrap gap-2">{action}</div>}
      </header>
      <div className="space-y-8">{children}</div>
    </div>
  );
}
export function Panel({
  title,
  note,
  action,
  children,
  className,
}: {
  title?: string;
  note?: ReactNode;
  action?: ReactNode;
  children: ReactNode;
  className?: string;
}) {
  return (
    <section className={cn("rounded-xl border bg-card p-5 sm:p-6", className)}>
      {(title || action) && (
        <div className="mb-4 flex flex-wrap items-start justify-between gap-3">
          <div>
            {title && <h2 className="text-lg font-semibold">{title}</h2>}
            {note && <p className="mt-0.5 text-sm text-muted-foreground">{note}</p>}
          </div>
          {action}
        </div>
      )}
      {children}
    </section>
  );
}
export function Stats({
  items,
}: {
  items: { label: string; value: ReactNode; note?: ReactNode }[];
}) {
  return (
    <dl className="grid grid-cols-2 gap-px overflow-hidden rounded-xl border bg-border lg:grid-cols-4">
      {items.map((s) => (
        <div key={s.label} className="flex flex-col bg-card p-4 sm:p-5">
          <dt className="text-sm text-muted-foreground">{s.label}</dt>
          <dd className="tnum mt-1 text-2xl font-semibold tracking-tight">{s.value}</dd>
          {s.note && <dd className="mt-1 text-xs text-muted-foreground">{s.note}</dd>}
        </div>
      ))}
    </dl>
  );
}
export function Empty({
  title,
  children,
  action,
}: {
  title: string;
  children?: ReactNode;
  action?: ReactNode;
}) {
  return (
    <div className="rounded-xl border border-dashed px-6 py-10 text-center">
      <p className="font-medium">{title}</p>
      {children && (
        <p className="mx-auto mt-1 max-w-md text-sm text-muted-foreground">{children}</p>
      )}
      {action && <div className="mt-4 flex justify-center">{action}</div>}
    </div>
  );
}
type Q = { isPending: boolean; error: Error | null; refetch: () => unknown };
/** Loading, failed, or ready: one wrapper so no screen forgets a state. */
export function Load<T>({
  q,
  children,
}: {
  q: Q & { data: T | undefined };
  children: (d: T) => ReactNode;
}) {
  if (q.data !== undefined) return <>{children(q.data)}</>;
  if (q.error)
    return (
      <div role="alert" className="rounded-xl border bg-danger-soft px-6 py-8 text-center">
        <p className="font-medium">{q.error.message}</p>
        <Button variant="outline" size="sm" className="mt-3" onClick={() => q.refetch()}>
          Try again
        </Button>
      </div>
    );
  return (
    <div role="status" className="space-y-3">
      <span className="sr-only">Loading</span>
      {[1, 2, 3].map((i) => (
        <div key={i} className="h-16 animate-pulse rounded-xl bg-muted" />
      ))}
    </div>
  );
}
const TONE: Record<string, string> = {
  good: "bg-positive-soft text-positive",
  wait: "bg-caution-soft text-caution",
  bad: "bg-danger-soft text-destructive",
  plain: "bg-muted text-muted-foreground",
  brand: "bg-accent text-accent-foreground",
};
const TONES: Record<string, keyof typeof TONE> = {
  confirmed: "good",
  completed: "good",
  approved: "good",
  qualified: "good",
  paid: "good",
  accepted: "good",
  active: "good",
  published: "good",
  resolved: "good",
  delivered: "brand",
  booked: "good",
  won: "good",
  requested: "wait",
  submitted: "wait",
  pending: "wait",
  pending_review: "wait",
  estimated: "wait",
  invoiced: "wait",
  open: "wait",
  new: "wait",
  in_progress: "wait",
  reviewing: "wait",
  disputed: "bad",
  no_show_learner: "bad",
  no_show_instructor: "bad",
  incomplete: "bad",
  suspended: "bad",
  rejected: "bad",
  revoked: "bad",
};
export const Status = ({ s, children }: { s: string; children?: ReactNode }) => (
  <span
    className={cn(
      "inline-flex whitespace-nowrap rounded-full px-2.5 py-0.5 text-xs font-medium",
      TONE[TONES[s] ?? "plain"],
    )}
  >
    {children ?? say(s)}
  </span>
);
export function Field({
  label,
  hint,
  error,
  children,
  className,
}: {
  label: string;
  hint?: ReactNode;
  error?: string;
  className?: string;
  children: (p: { id: string; "aria-describedby"?: string; "aria-invalid"?: boolean }) => ReactNode;
}) {
  const id = useId();
  return (
    <div className={cn("space-y-1.5", className)}>
      <Label htmlFor={id}>{label}</Label>
      {children({
        id,
        "aria-describedby": hint || error ? id + "-h" : undefined,
        "aria-invalid": error ? true : undefined,
      })}
      {(error || hint) && (
        <p
          id={id + "-h"}
          className={cn("text-xs", error ? "text-destructive" : "text-muted-foreground")}
        >
          {error || hint}
        </p>
      )}
    </div>
  );
}
export const Select = ({ className, ...p }: SelectHTMLAttributes<HTMLSelectElement>) => (
  <select
    {...p}
    className={cn(
      "h-11 w-full rounded-md border border-input bg-card px-3 text-base disabled:opacity-50 sm:h-10 sm:text-sm",
      className,
    )}
  />
);
export function Check({
  checked,
  onChange,
  children,
}: {
  checked: boolean;
  onChange: (v: boolean) => void;
  children: ReactNode;
}) {
  const id = useId();
  return (
    <div className="flex items-start gap-3">
      <Checkbox
        id={id}
        checked={checked}
        onCheckedChange={(v) => onChange(v === true)}
        className="mt-0.5 h-5 w-5"
      />
      <label htmlFor={id} className="text-sm leading-relaxed">
        {children}
      </label>
    </div>
  );
}
export function Modal({
  open,
  onClose,
  title,
  note,
  children,
}: {
  open: boolean;
  onClose: () => void;
  title: string;
  note?: ReactNode;
  children: ReactNode;
}) {
  return (
    <Dialog open={open} onOpenChange={(o) => !o && onClose()}>
      <DialogContent className="max-h-[90vh] overflow-y-auto">
        <DialogHeader>
          <DialogTitle>{title}</DialogTitle>
          <DialogDescription>{note ?? ""}</DialogDescription>
        </DialogHeader>
        {children}
      </DialogContent>
    </Dialog>
  );
}
export const Busy = ({ busy, children, ...p }: ButtonProps & { busy?: boolean }) => (
  <Button {...p} disabled={p.disabled || busy} aria-busy={busy}>
    {busy ? "Working…" : children}
  </Button>
);
export function Table({
  head,
  children,
  caption,
}: {
  head: ReactNode[];
  children: ReactNode;
  caption: string;
}) {
  return (
    <div
      className="relative overflow-x-auto rounded-xl border bg-card"
      tabIndex={0}
      role="region"
      aria-label={caption}
    >
      <table className="w-full min-w-[42rem] text-left text-sm">
        <caption className="sr-only">{caption}</caption>
        <thead className="border-b text-muted-foreground">
          <tr>
            {head.map((h, i) => (
              <th key={i} scope="col" className="px-4 py-3 font-medium">
                {h}
              </th>
            ))}
          </tr>
        </thead>
        <tbody className="tnum divide-y [&_td]:px-4 [&_td]:py-3 [&_td]:align-top">{children}</tbody>
      </table>
    </div>
  );
}
export function Tabs<T extends string>({
  value,
  onChange,
  items,
}: {
  value: T;
  onChange: (v: T) => void;
  items: readonly (readonly [T, string])[];
}) {
  return (
    <div role="group" aria-label="Sections" className="flex gap-1 overflow-x-auto border-b">
      {items.map(([v, l]) => (
        <button
          key={v}
          type="button"
          aria-pressed={v === value}
          onClick={() => onChange(v)}
          className={cn(
            "-mb-px min-h-11 whitespace-nowrap border-b-2 px-3 text-sm font-medium",
            v === value
              ? "border-primary text-foreground"
              : "border-transparent text-muted-foreground hover:text-foreground",
          )}
        >
          {l}
        </button>
      ))}
    </div>
  );
}
export const Facts = ({ items }: { items: [string, ReactNode][] }) => (
  <dl className="grid gap-x-8 gap-y-4 sm:grid-cols-2">
    {items
      .filter(([, v]) => v !== null && v !== undefined && v !== "")
      .map(([k, v]) => (
        <div key={k}>
          <dt className="text-sm text-muted-foreground">{k}</dt>
          <dd className="mt-0.5 break-words font-medium">{v}</dd>
        </div>
      ))}
  </dl>
);
export const Tags = ({ items }: { items: string[] }) => (
  <ul className="flex flex-wrap gap-1.5">
    {items.map((t) => (
      <li
        key={t}
        className="rounded-md bg-secondary px-2 py-1 text-xs font-medium text-secondary-foreground"
      >
        {t}
      </li>
    ))}
  </ul>
);
export const DataRules = () => (
  <ul className="list-disc space-y-1.5 pl-5 text-sm text-muted-foreground">
    <li>Use only fictional, synthetic or public practice data.</li>
    <li>
      Employees do not share their screen, upload company files or give access to company systems.
    </li>
    <li>Sessions are not recorded or transcribed.</li>
    <li>
      Leave company names, customer names and confidential details out of messages and requests.
    </li>
    <li>If something confidential comes up, stop the session and report it.</li>
  </ul>
);
