import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { handlePreflight, jsonResponse } from "../_shared/cors.ts";

type StaffLoginRequest = {
  employee_code?: string;
  password?: string;
};

type StaffLookupRow = {
  user_id: string;
  employee_code: string;
  profiles: {
    id: string;
    email: string | null;
    full_name: string | null;
    is_active: boolean | null;
  };
};

type RoleAssignmentRow = {
  role: string;
  is_active: boolean;
  is_primary: boolean;
};

const EMPLOYEE_CODE_REGEX = /^[A-Za-z0-9_-]{4,40}$/;
const STAFF_ROLES = ["doctor", "nurse", "lab_staff", "pharmacy_staff", "admin"];
const OTP_TTL_MS = 5 * 60 * 1000; // 5 minutes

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

  let payload: StaffLoginRequest;
  try {
    payload = await req.json();
  } catch {
    return jsonResponse({ error: "invalid_json" }, { status: 400 });
  }

  const employeeCode = (payload.employee_code ?? "").trim();
  const password = payload.password ?? "";

  if (!EMPLOYEE_CODE_REGEX.test(employeeCode) || password.length < 8) {
    return jsonResponse({ error: "invalid_credentials" }, { status: 401 });
  }

  // 1. Look up staff account
  const { data, error } = await admin
    .from("staff_accounts")
    .select("user_id, employee_code, profiles!inner(id,email,full_name,is_active)")
    .ilike("employee_code", employeeCode)
    .maybeSingle();

  if (error || !data) {
    return jsonResponse({ error: "invalid_credentials" }, { status: 401 });
  }

  const staff = data as unknown as StaffLookupRow;
  const profile = staff.profiles;
  if (!profile?.email) {
    return jsonResponse({ error: "invalid_credentials" }, { status: 401 });
  }
  if (profile.is_active === false) {
    return jsonResponse({ error: "account_disabled" }, { status: 403 });
  }

  // 2. Verify role
  const { data: roleData, error: roleError } = await admin
    .from("user_role_assignments")
    .select("role, is_active, is_primary")
    .eq("user_id", staff.user_id)
    .eq("is_active", true)
    .in("role", STAFF_ROLES)
    .order("is_primary", { ascending: false })
    .order("updated_at", { ascending: false })
    .limit(1)
    .maybeSingle();

  if (roleError || !roleData) {
    return jsonResponse({ error: "account_not_provisioned" }, { status: 403 });
  }

  const roleAssignment = roleData as unknown as RoleAssignmentRow;
  if (!STAFF_ROLES.includes(roleAssignment.role)) {
    return jsonResponse({ error: "account_not_provisioned" }, { status: 403 });
  }

  // 3. Verify password against Supabase auth
  const tokenRes = await fetch(`${supabaseUrl}/auth/v1/token?grant_type=password`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      apikey: anonKey,
      Authorization: `Bearer ${anonKey}`,
    },
    body: JSON.stringify({ email: profile.email, password }),
  });

  if (tokenRes.status === 400 || tokenRes.status === 401) {
    return jsonResponse({ error: "invalid_credentials" }, { status: 401 });
  }
  if (!tokenRes.ok) {
    return jsonResponse({ error: "auth_provider_error" }, { status: 502 });
  }

  const tokenJson = await tokenRes.json();
  const authUserId = tokenJson?.user?.id as string | undefined;
  if (!authUserId || authUserId !== staff.user_id) {
    return jsonResponse({ error: "invalid_credentials" }, { status: 401 });
  }

  // 4. Password verified — send OTP via Supabase's email service (uses your configured Gmail SMTP)
  const otpRes = await fetch(`${supabaseUrl}/auth/v1/otp`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      apikey: anonKey,
      Authorization: `Bearer ${anonKey}`,
    },
    body: JSON.stringify({
      email: profile.email,
      create_user: false,
    }),
  });

  if (!otpRes.ok) {
    const body = await otpRes.text();
    console.error("OTP send failed:", otpRes.status, body);
    return jsonResponse({ error: "otp_send_failed" }, { status: 502 });
  }

  // 5. Store session so verify-otp can return the full staff profile
  const responsePayload = {
    auth_id: authUserId,
    profile_id: profile.id,
    email: profile.email,
    full_name: profile.full_name,
    role: roleAssignment.role,
    employee_code: staff.employee_code,
    is_active: profile.is_active ?? true,
  };

  await admin.from("staff_otp").delete().eq("auth_id", authUserId).eq("used", false);

  const { data: otpRow, error: otpError } = await admin
    .from("staff_otp")
    .insert({
      auth_id: authUserId,
      otp_hash: "supabase_managed",
      response_payload: responsePayload,
      expires_at: new Date(Date.now() + OTP_TTL_MS).toISOString(),
    })
    .select("session_token")
    .single();

  if (otpError || !otpRow) {
    console.error("OTP store failed:", otpError);
    return jsonResponse({ error: "otp_store_failed" }, { status: 500 });
  }

  return jsonResponse({
    otp_required: true,
    session_token: otpRow.session_token,
  });
});
