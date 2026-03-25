import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

export function getSupabaseUrl(): string {
  const url = Deno.env.get("SUPABASE_URL");
  if (!url) throw new Error("Missing SUPABASE_URL");
  return url;
}

export function getSupabaseAnonKey(): string {
  const key = Deno.env.get("SUPABASE_ANON_KEY");
  if (!key) throw new Error("Missing SUPABASE_ANON_KEY");
  return key;
}

export function getSupabaseServiceRoleKey(): string {
  // Supabase CLI disallows secrets starting with SUPABASE_.
  // Prefer SERVICE_ROLE_KEY (set via `supabase secrets set`).
  const key =
    Deno.env.get("SERVICE_ROLE_KEY") ??
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!key) throw new Error("Missing SERVICE_ROLE_KEY");
  return key;
}

export function createUserClient(authHeader: string | null) {
  return createClient(getSupabaseUrl(), getSupabaseAnonKey(), {
    global: {
      headers: authHeader ? { Authorization: authHeader } : {},
    },
    auth: { persistSession: false },
  });
}

export function createServiceClient() {
  return createClient(getSupabaseUrl(), getSupabaseServiceRoleKey(), {
    auth: { persistSession: false },
  });
}

