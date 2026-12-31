import { createClient } from "@supabase/supabase-js";
import { execFileSync } from "node:child_process";
import assert from "node:assert/strict";

// Tests run only against a throwaway local database.
export const URL_ = process.env.TEST_SUPABASE_URL ?? "http://127.0.0.1:54321";
export const KEY = process.env.TEST_SUPABASE_KEY;
export const SCHEMA = process.env.TEST_DB_SCHEMA ?? "exchange";
const PG = process.env.TEST_DATABASE_URL ?? "postgres://postgres@127.0.0.1:54322/exchange";
if (!/127\.0\.0\.1|localhost/.test(URL_ + PG))
  throw new Error("Refusing to run tests against a remote database.");
if (!KEY) throw new Error("Set TEST_SUPABASE_KEY to the local anon key.");

export const sql = (q) =>
  execFileSync("psql", [PG, "-v", "ON_ERROR_STOP=1", "-qAtc", q], {
    encoding: "utf8",
    env: { ...process.env, PGOPTIONS: `-c search_path=${SCHEMA}` },
  }).trim();
export const anon = () =>
  createClient(URL_, KEY, { auth: { persistSession: false }, db: { schema: SCHEMA } });
const run = Math.random().toString(36).slice(2, 8);

export async function person(name, kind) {
  const c = anon();
  const email = `${name.toLowerCase()}.${run}@example.test`;
  const { data, error } = await c.auth.signUp({
    email,
    password: "Local-test-9431",
    options: { data: { full_name: name, kind } },
  });
  if (error) throw error;
  return {
    c,
    id: data.user.id,
    email,
    name,
    rpc: async (fn, args) => {
      const r = await c.rpc(fn, args);
      if (r.error) throw Object.assign(new Error(r.error.message), { hint: r.error.hint });
      return r.data;
    },
  };
}
export const refuses = (promise, pattern) =>
  assert.rejects(promise, (e) => (assert.match(e.message, pattern), true));
export const hours = (n) => {
  const d = new Date(Date.now() + n * 36e5);
  d.setUTCMinutes(0, 0, 0);
  return d.toISOString();
};
export const balance = (org) => {
  const [a, r, u] = sql(
    `select available,reserved,redeemed from credit_accounts where org_id='${org}'`,
  )
    .split("|")
    .map(Number);
  return { available: a, reserved: r, redeemed: u };
};
export const past = (id, h = 2) =>
  sql(
    `update bookings set starts_at=now()-interval '${h} hours', ends_at=now()-interval '${h - 1} hours' where id='${id}'`,
  );

export const PDF = Buffer.from("%PDF-1.4 a fictional resume").toString("base64");
export const application = (module) => ({
  p_projects: [
    { title: "Lab notes", summary: "I built prompts that tidy lab notes.", link: "" },
    { title: "Club site", summary: "I made a site for my club.", link: "https://example.com/club" },
  ],
  p_approaches: [
    {
      module_id: module,
      title: "How I tidy messy notes",
      approach: "I show my own prompts, then we build yours together on made-up notes.",
    },
  ],
  p_agreed: true,
  p_resume_name: "resume.pdf",
  p_resume: PDF,
});
export const LIMITS = {
  ai: "Claude with a company account",
  scripts: "Only with approval",
  connections: "No",
  results: "Company folders only",
  off_limits: "Customer records",
  approver: "Not confirmed",
};
export const NOTE = {
  problem: "Updates take an hour",
  used: "A saved prompt, because Claude is allowed",
  works: "Paste the notes and read the draft",
  change: "Edit the headings",
  checked: "Three sets of made-up notes",
  watch: "Check dates against your notes",
};
export const PROBLEM = {
  slow: "I rewrite notes into an update",
  today: "By hand every Friday",
  result: "A one-page draft in ten minutes",
};
/** A company with credits, two employees, an admin, a qualified instructor and the founder. */
export async function world() {
  const [founder, boss, ann, bob, tess, sam] = await Promise.all([
    person("Founder", "professional"),
    person("Boss", "professional"),
    person("Ann", "professional"),
    person("Bob", "professional"),
    person("Tess", "eic"),
    person("Sam", "eic"),
  ]);
  sql(`insert into platform_admins(user_id) values ('${founder.id}')`);
  const org = await boss.rpc("create_organization", {
    p_name: "Acme " + run,
    p_industry: "Testing",
    p_software: ["Claude"],
  });
  await founder.rpc("admin_set_organization_status", { p_org: org, p_status: "approved" });
  for (const p of [ann, bob])
    await p.rpc("accept_invite", {
      p_token: await boss.rpc("invite_member", { p_org: org, p_email: p.email }),
    });
  const purchase = await founder.rpc("admin_record_purchase", {
    p_org: org,
    p_name: "Pilot",
    p_credits: 20,
    p_amount_cents: 50000,
    p_invoice: "INV-" + org.slice(0, 8),
  });
  await refuses(
    founder.rpc("admin_update_purchase", { p_purchase: purchase, p_action: "allocate" }),
    /digital limits before adding credits/,
  );
  await boss.rpc("set_digital_limits", { p_org: org, p_software: ["Claude"], p_limits: LIMITS });
  await founder.rpc("admin_update_purchase", { p_purchase: purchase, p_action: "allocate" });
  const module = sql("select id from modules where slug='ai-workplace-productivity'");
  await tess.rpc("apply_to_teach", {
    p_motivation: "I enjoy teaching practical tools.",
    p_experience: "I tutored classmates for two years.",
    ...application(module),
  });
  await founder.rpc("admin_review_application", {
    p_application: sql(`select id from instructor_applications where user_id='${tess.id}'`),
    p_approve: true,
    p_note: "",
  });
  sql(
    `insert into instructor_qualifications(user_id,module_id,version_id,status,test_score) select '${tess.id}',module_id,id,'qualified',100 from module_versions where module_id='${module}' and is_current`,
  );
  await tess.rpc("add_availability", {
    p_purpose: "teaching",
    p_windows: [1, 2, 3, 4, 5, 6].map((d) => ({
      start: hours(24 * d + 24),
      end: hours(24 * d + 34),
    })),
  });
  const book = (who, at, extra = {}) =>
    who.rpc("create_booking", {
      p_module: module,
      p_custom_request: null,
      p_instructor: tess.id,
      p_start: at,
      p_software: "Claude",
      p_level: "beginner",
      p_problem: PROBLEM,
      p_extra_limit: "",
      p_limits_confirmed: true,
      p_acknowledged: true,
      p_client_key: crypto.randomUUID(),
      ...extra,
    });
  const accept = (id) =>
    tess.rpc("respond_booking", {
      p_booking: id,
      p_accept: true,
      p_acknowledged: true,
      p_meeting_url: "https://meet.example.com/abc",
      p_note: "",
    });
  return { founder, boss, ann, bob, tess, sam, org, module, purchase, book, accept };
}
