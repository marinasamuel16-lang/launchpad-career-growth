import { useMutation, useQuery, useQueryClient, type QueryKey } from "@tanstack/react-query";
import { toast } from "sonner";
import { db } from "@/integrations/supabase/client";
import type { Limits } from "@/lib/model";

export class ApiError extends Error {
  hint?: string;
  constructor(message: string, hint?: string) {
    super(message);
    this.hint = hint;
  }
}
type PgError = { message: string; hint?: string | null; code?: string };

/** Messages raised by our own database functions are written for people. Anything else is not. */
function toApiError(e: PgError): ApiError {
  if (e.code === "P0001") return new ApiError(e.message, e.hint ?? undefined);
  console.error(e);
  if (e.code === "23514" || e.code === "22P02" || e.code === "23502")
    return new ApiError("Some of the details are missing or too long. Please check the form.");
  if (e.code === "42501" || e.code === "PGRST301")
    return new ApiError("You don't have access to do that.");
  if (/fetch|network/i.test(e.message))
    return new ApiError("We couldn't reach LaunchPad. Check your connection and try again.");
  return new ApiError("Something went wrong on our side. Please try again.");
}

export async function rpc<T = unknown>(fn: string, args?: Record<string, unknown>): Promise<T> {
  const { data, error } = await db().rpc(fn, args);
  if (error) throw toApiError(error);
  return data as T;
}
export async function rows<T>(
  query: PromiseLike<{ data: unknown; error: PgError | null }>,
): Promise<T> {
  const { data, error } = await query;
  if (error) throw toApiError(error);
  return data as T;
}

export const useRpc = <T>(fn: string, args?: Record<string, unknown>, enabled = true) =>
  useQuery({ queryKey: [fn, args ?? null], queryFn: () => rpc<T>(fn, args), enabled });
export const useRows = <T>(
  key: QueryKey,
  query: () => PromiseLike<{ data: unknown; error: PgError | null }>,
  enabled = true,
) => useQuery({ queryKey: key, queryFn: () => rows<T>(query()), enabled });

/** Run a change, tell the person, and refresh everything on screen. */
export function useAction<A = void>(
  run: (a: A) => Promise<unknown>,
  done?: string | ((r: unknown) => string),
  after?: (r: unknown) => void,
) {
  const cache = useQueryClient();
  return useMutation({
    mutationFn: run,
    onSuccess: async (r) => {
      await cache.invalidateQueries();
      if (done) toast.success(typeof done === "function" ? done(r) : done);
      after?.(r);
    },
    onError: (e: Error) => toast.error(e.message),
  });
}

export type Org = {
  id: string;
  name: string;
  status: "pending" | "approved" | "suspended";
  role: "admin" | "employee";
  member_id: string;
  credit_limit: number | null;
  approved_software: string[];
  limits: Limits;
  limits_set_at: string | null;
};
export type Me = {
  id: string;
  kind: "eic" | "professional";
  status: string;
  full_name: string;
  timezone: string;
  onboarded: boolean;
  is_admin: boolean;
  instructor: "none" | "submitted" | "approved" | "rejected";
  org: Org | null;
  unread: number;
};
export type Settings = {
  environment: "production" | "demo";
  minutes_per_credit: number;
  instructor_rate_cents: number;
  cancel_free_hours: number;
  late_cancel_charge_pct: number;
  no_show_charge_pct: number;
  min_notice_hours: number;
  max_advance_days: number;
  auto_complete_hours: number;
  data_rules_version: string;
  min_group_size: number;
};
export type Module = {
  id: string;
  slug: string;
  title: string;
  summary: string;
  audience: string;
  duration_minutes: number;
  credits: number;
  skill_level: string;
  objectives: string[];
  software_options: string[];
  status: string;
  module_versions?: { id: string; version: string; is_current: boolean; notes: string }[];
};
export type Person = { id: string; full_name: string; headline: string; timezone?: string };
export type Booking = {
  id: string;
  org_id: string;
  learner_id: string;
  instructor_id: string;
  module_id: string | null;
  version_id: string | null;
  custom_request_id: string | null;
  title: string;
  software: string;
  level: string;
  /** What is slow, broken or frustrating. The other answers are in problem. */
  objective: string;
  problem: { today?: string; result?: string; users?: string; costly?: string };
  limits: Limits & { programs?: string[] };
  starts_at: string;
  ends_at: string;
  credits: number;
  status: string;
  needs_resolution: boolean;
  meeting_url: string | null;
  proposed_start: string | null;
  proposed_by: string | null;
  status_note: string;
  closed_at: string | null;
  created_at: string;
  learner: Person | null;
  instructor: Person | null;
  organizations?: { name: string } | null;
};
export const BOOKING =
  "*, learner:profiles!bookings_learner_id_fkey(id,full_name,headline,timezone), instructor:profiles!bookings_instructor_id_fkey(id,full_name,headline,timezone)";

export const useMe = () =>
  useQuery({ queryKey: ["whoami"], queryFn: () => rpc<Me | null>("whoami"), staleTime: 30_000 });
export const useSettings = () =>
  useQuery({
    queryKey: ["public_settings"],
    queryFn: () => rpc<Settings>("public_settings"),
    staleTime: 300_000,
  });
export const useModules = () =>
  useRows<Module[]>(["modules"], () =>
    db().from("modules").select("*, module_versions(id,version,is_current,notes)").order("sort"),
  );
