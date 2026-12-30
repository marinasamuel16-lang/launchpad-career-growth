import { useEffect, useState } from "react";
import type { Session } from "@supabase/supabase-js";
import { db } from "@/integrations/supabase/client";

/** undefined while loading, null when signed out. */
export function useSession() {
  const [session, setSession] = useState<Session | null | undefined>(undefined);
  useEffect(() => {
    db()
      .auth.getSession()
      .then(({ data }) => setSession(data.session));
    const { data } = db().auth.onAuthStateChange((_e, s) => setSession(s));
    return () => data.subscription.unsubscribe();
  }, []);
  return session;
}
