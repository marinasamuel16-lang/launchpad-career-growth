export const localZone = () => Intl.DateTimeFormat().resolvedOptions().timeZone;
const f = (o: Intl.DateTimeFormatOptions, tz?: string) =>
  new Intl.DateTimeFormat("en-US", { ...o, timeZone: tz || localZone() });
export const day = (d: string | Date, tz?: string) =>
  f({ weekday: "short", month: "short", day: "numeric" }, tz).format(new Date(d));
export const date = (d: string | Date, tz?: string) =>
  f({ month: "short", day: "numeric", year: "numeric" }, tz).format(new Date(d));
export const time = (d: string | Date, tz?: string) =>
  f({ hour: "numeric", minute: "2-digit" }, tz).format(new Date(d));
export const when = (d: string | Date, tz?: string) =>
  f(
    {
      weekday: "short",
      month: "short",
      day: "numeric",
      hour: "numeric",
      minute: "2-digit",
      timeZoneName: "short",
    },
    tz,
  ).format(new Date(d));
export const money = (cents: number, whole = false) =>
  new Intl.NumberFormat("en-US", {
    style: "currency",
    currency: "USD",
    minimumFractionDigits: whole && cents % 100 === 0 ? 0 : 2,
  }).format((cents ?? 0) / 100);
export const plural = (n: number, one: string, many = one + "s") =>
  `${n.toLocaleString("en-US")} ${n === 1 ? one : many}`;
export const minutes = (a: string, b: string) =>
  Math.round((Date.parse(b) - Date.parse(a)) / 60000);
export const list = (s: string) =>
  s
    .split(",")
    .map((x) => x.trim())
    .filter(Boolean)
    .slice(0, 20);

const LABELS: Record<string, string> = {
  requested: "Waiting for instructor",
  confirmed: "Confirmed",
  delivered: "Awaiting review",
  completed: "Completed",
  declined: "Declined",
  cancelled: "Cancelled",
  expired: "Expired",
  no_show_learner: "Learner absent",
  no_show_instructor: "Instructor absent",
  incomplete: "Incomplete",
  disputed: "In dispute",
  in_progress: "In progress",
  pending_review: "Ready for practice lesson",
  data_disclosure: "Possible data disclosure",
};
export const label = (s: string) =>
  LABELS[s] ?? s.charAt(0).toUpperCase() + s.slice(1).replaceAll("_", " ");

export function downloadFile(
  name: string,
  mime: string,
  content: string | Uint8Array<ArrayBuffer>,
) {
  const url = URL.createObjectURL(new Blob([content], { type: mime }));
  const a = Object.assign(document.createElement("a"), { href: url, download: name });
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}
/** Cells starting with = + - @ would run as formulas in a spreadsheet, so they are quoted. */
export function csv(header: string[], data: (string | number | null)[][]) {
  const cell = (v: string | number | null) => {
    let s = String(v ?? "");
    if (typeof v === "string" && /^[=+\-@\t\r]/.test(s)) s = "'" + s;
    return /[",\n]/.test(s) ? `"${s.replaceAll('"', '""')}"` : s;
  };
  return "\ufeff" + [header, ...data].map((r) => r.map(cell).join(",")).join("\r\n");
}
