import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { handlePreflight, jsonResponse } from "../_shared/cors.ts";

type StaffForgotPasswordRequest = {
  employee_code?: string;
  redirect_to?: string;
};

type StaffEmailLookupRow = {
  profiles: {
    email: string | null;
  };
};

const EMPLOYEE_CODE_REGEX = /^[A-Za-z0-9_-]{4,40}$/;
const DEFAULT_RESET_REDIRECT = "hms-team7://auth/reset";

Deno.serve(async (req) => {
  const preflight = handlePreflight(req);
  if (preflight) return preflight;

  if (req.method !== "POST") {
    return jsonResponse({ error: "method_not_allowed" }, { status: 405 });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";

  if (!supabaseUrl || !serviceRoleKey || !anonKey) {
    return jsonResponse({ error: "server_not_configured" }, { status: 500 });
  }

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  let payload: StaffForgotPasswordRequest;
  try {
    payload = await req.json();
  } catch {
    return jsonResponse({ error: "invalid_json" }, { status: 400 });
  }

  const employeeCode = (payload.employee_code ?? "").trim();
  const redirectTo = (payload.redirect_to ?? "").trim() || DEFAULT_RESET_REDIRECT;

  if (!EMPLOYEE_CODE_REGEX.test(employeeCode)) {
    return jsonResponse({ ok: true });
  }

  const { data, error } = await admin
    .from("staff_accounts")
    .select("profiles!inner(email)")
    .ilike("employee_code", employeeCode)
    .maybeSingle();

  if (error || !data) {
    // Do not reveal if employee code exists.
    return jsonResponse({ ok: true });
  }

  const row = data as unknown as StaffEmailLookupRow;
  const email = row.profiles?.email;
  if (!email) {
    return jsonResponse({ ok: true });
  }

  const recoverRes = await fetch(`${supabaseUrl}/auth/v1/recover`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      apikey: anonKey,
      Authorization: `Bearer ${anonKey}`,
    },
    body: JSON.stringify({
      email,
      redirect_to: redirectTo,
    }),
  });

  if (!recoverRes.ok) {
    return jsonResponse({ error: "auth_provider_error" }, { status: 502 });
  }

  return jsonResponse({ ok: true });
});
