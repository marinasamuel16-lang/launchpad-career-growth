// Prints the SQL that installs Exchange.
//   node scripts/build-sql.mjs live   schemas exchange + exchange_app, for real customers
//   node scripts/build-sql.mjs demo   schemas exchange_demo + exchange_demo_app, plus the fictional data
// The demonstration signs people in with a database role of its own. That role can use the demonstration and nothing
// else, so the shared demonstration password opens no door into the Career Hub or the live Exchange.
import { readFileSync, readdirSync } from "node:fs";
const kind = process.argv[2];
if (!["live", "demo"].includes(kind)) throw new Error("Say which one: live or demo.");
const root = new URL("../supabase/", import.meta.url);
const read = (p) => readFileSync(new URL(p, root), "utf8");
let sql = readdirSync(new URL("migrations/", root))
  .filter((f) => f.endsWith(".sql"))
  .sort()
  .map((f) => read(`migrations/${f}`))
  .join("\n");
if (kind === "demo") {
  const swap = (s) =>
    s
      .replace(/\bexchange_app\b/g, "exchange_demo_app")
      .replace(/\bexchange\b(?=[.;' ])/g, "exchange_demo")
      .replace(/\bexchange_on_signup\b/g, "exchange_demo_on_signup");
  const role = `do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'exchange_demo_member') then create role exchange_demo_member nologin; end if;
end $$;
grant exchange_demo_member to authenticator;
`;
  sql = role + swap(sql).replace(/\bauthenticated\b/g, "exchange_demo_member");
  const start = "insert into exchange_demo.platform_settings (id) values (1);";
  if (!sql.includes(start)) throw new Error("The settings row moved. Update this script.");
  sql = sql.replace(
    start,
    "insert into exchange_demo.platform_settings (id, environment) values (1, 'demo');",
  );
  const seed = swap(read("demo/seed.sql"))
    .replace(
      "member_role constant text := 'authenticated'",
      "member_role constant text := 'exchange_demo_member'",
    )
    .replace("from public, anon, authenticated;", "from public, anon, exchange_demo_member;");
  sql += "\n" + seed;
  // Anyone can open the demonstration as its administrator, so that role never sees the answer keys.
  sql += "\nrevoke select on exchange_demo.assessment_keys from exchange_demo_member;\n";
}
process.stdout.write(sql);
