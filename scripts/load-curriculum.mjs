// Loads packages made by package-curriculum.mjs, signed in as a LaunchPad administrator. The same thing the Modules page does.
//   SUPABASE_URL=... SUPABASE_KEY=<publishable key> ADMIN_EMAIL=... ADMIN_PASSWORD=... node scripts/load-curriculum.mjs a.json b.json
import { readFileSync } from "node:fs";
import { createClient } from "@supabase/supabase-js";
const {
  SUPABASE_URL,
  SUPABASE_KEY,
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  DB_SCHEMA = "exchange",
} = process.env;
const db = createClient(SUPABASE_URL, SUPABASE_KEY, {
  auth: { persistSession: false },
  db: { schema: DB_SCHEMA },
});
const { error } = await db.auth.signInWithPassword({
  email: ADMIN_EMAIL,
  password: ADMIN_PASSWORD,
});
if (error) throw error;
for (const f of process.argv.slice(2)) {
  const r = await db.rpc("admin_import_curriculum", { p: JSON.parse(readFileSync(f, "utf8")) });
  if (r.error) throw new Error(`${f}: ${r.error.message}`);
  console.log(f, r.data);
}
