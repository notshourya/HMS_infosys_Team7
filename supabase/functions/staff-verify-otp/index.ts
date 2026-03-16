import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { handlePreflight, jsonResponse } from "../_shared/cors.ts";

type VerifyOTPRequest = {
  session_token?: string;
  otp_code?: string;
};

type OTPRow = {
  session_token: string;
  auth_id: string;
  response_payload: Record<string, unknown>;
  expires_at: string;
  used: boolean;
};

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

  let payload: VerifyOTPRequest;
  try {
    payload = await req.json();
  } catch {
    return jsonResponse({ error: "invalid_json" }, { status: 400 });
  }

  const sessionToken = (payload.session_token ?? "").trim();
  const otpCode = (payload.otp_code ?? "").trim();

  if (!sessionToken || !/^\d{6}$/.test(otpCode)) {
    return jsonResponse({ error: "invalid_request" }, { status: 400 });
  }

  // 1. Look up session in DB
  const { data, error } = await admin
    .from("staff_otp")
    .select("*")
    .eq("session_token", sessionToken)
    .eq("used", false)
    .gt("expires_at", new Date().toISOString())
    .maybeSingle();

  if (error || !data) {
    return jsonResponse({ error: "invalid_or_expired_session" }, { status: 401 });
  }

  const otpRow = data as unknown as OTPRow;
  const responsePayload = otpRow.response_payload;
  const email = responsePayload.email as string | undefined;

  if (!email) {
    return jsonResponse({ error: "invalid_or_expired_session" }, { status: 401 });
  }

  // 2. Verify OTP via Supabase — try magiclink first, fall back to email
  let verifyJson: Record<string, unknown> | null = null;

  for (const type of ["magiclink", "email"]) {
    const verifyRes = await fetch(`${supabaseUrl}/auth/v1/verify`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: anonKey,
        Authorization: `Bearer ${anonKey}`,
      },
      body: JSON.stringify({ email, token: otpCode, type }),
    });

    if (verifyRes.ok) {
      verifyJson = await verifyRes.json();
      break;
    }

    const status = verifyRes.status;
    if (status === 400 || status === 401 || status === 422) {
      // Wrong code or type mismatch — try next type
      continue;
    }

    // Unexpected error
    const body = await verifyRes.text();
    console.error(`OTP verify failed (type=${type}):`, status, body);
    return jsonResponse({ error: "otp_verify_error" }, { status: 502 });
  }

  if (!verifyJson) {
    return jsonResponse({ error: "invalid_otp" }, { status: 401 });
  }

  // 3. Mark OTP as used
  await admin
    .from("staff_otp")
    .update({ used: true })
    .eq("session_token", sessionToken);

  // 4. Return stored staff profile merged with real session tokens
  return jsonResponse({
    ...responsePayload,
    access_token: verifyJson.access_token,
    refresh_token: verifyJson.refresh_token,
  });
});
