import { createClient, type SupabaseClient } from "@supabase/supabase-js";

// Browser client. It carries only the public key: every permission is enforced in the database.
let client: SupabaseClient | undefined;

export function db(): SupabaseClient {
  if (!client) {
    const url = import.meta.env.VITE_SUPABASE_URL as string | undefined;
    const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY as string | undefined;
    if (!url || !key) throw new Error("The database address is not configured. See .env.example.");
    const inBrowser = typeof window !== "undefined";
    client = createClient(url, key, {
      auth: {
        persistSession: inBrowser,
        autoRefreshToken: inBrowser,
        detectSessionInUrl: inBrowser,
      },
    });
  }
  return client;
}
