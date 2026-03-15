import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { handlePreflight, jsonResponse } from "../_shared/cors.ts";

type StaffRole = "admin" | "doctor" | "nurse" | "lab_staff" | "pharmacy_staff";

type StaffProvisionRow = {
  email?: string;
  role?: string;
  full_name?: string;
  department_id?: string | null;
  designation?: string | null;
  license_no?: string | null;
  specialization?: string | null;
  weekly_min_hours?: number | null;
  is_department_head?: boolean | null;
  can_override_schedule?: boolean | null;
  sla_approve_hours?: number | null;
};

type StaffProvisionRequest = {
  staff?: StaffProvisionRow[];
};

type FailedRow = {
  index: number;
  email: string;
  reason: string;
};

type CreatedRow = {
  index: number;
  email: string;
  employee_code: string;
  role: string;
  email_sent: boolean;
  invite_link: string; // non-empty only when email_sent is false
};

const ALLOWED_STAFF_ROLES = new Set<StaffRole>([
  "admin",
  "doctor",
  "nurse",
  "lab_staff",
  "pharmacy_staff",
]);

const ROLE_SERIES_START: Record<StaffRole, number> = {
  doctor: 1001,
  nurse: 2001,
  lab_staff: 3001,
  pharmacy_staff: 4001,
  admin: 5001,
};

const ROLE_SERIES_END: Record<StaffRole, number> = {
  doctor: 1999,
  nurse: 2999,
  lab_staff: 3999,
  pharmacy_staff: 4999,
  admin: 5999,
};

function normalizeRole(value: string): string {
  return value.trim().toLowerCase();
}

function toNullableText(value?: string | null): string | null {
  const normalized = (value ?? "").trim();
  return normalized.length > 0 ? normalized : null;
}

function normalizeWeeklyHours(value: number | null | undefined): number {
  if (!value || Number.isNaN(value)) return 40;
  return Math.min(Math.max(Math.floor(value), 1), 120);
}

function normalizeSlaHours(value: number | null | undefined): number {
  if (!value || Number.isNaN(value)) return 24;
  return Math.min(Math.max(Math.floor(value), 1), 168);
}

async function generateEmployeeCode(
  admin: ReturnType<typeof createClient>,
  role: StaffRole,
): Promise<string | null> {
  const start = ROLE_SERIES_START[role];
  const end = ROLE_SERIES_END[role];

  const { data, error } = await admin
    .from("staff_accounts")
    .select("employee_code");

  if (error) return null;

  let maxCode = start - 1;
  for (const row of data ?? []) {
    const num = parseInt(row.employee_code, 10);
    if (!isNaN(num) && num >= start && num <= end) {
      if (num > maxCode) maxCode = num;
    }
  }

  const next = maxCode + 1;
  if (next > end) return null;

  return String(next);
}

async function upsertRoleEntity(
  admin: ReturnType<typeof createClient>,
  role: StaffRole,
  userId: string,
  row: StaffProvisionRow,
): Promise<string | null> {
  const departmentId = toNullableText(row.department_id);
  const designation = toNullableText(row.designation);
  const licenseNo = toNullableText(row.license_no);
  const weeklyMinHours = normalizeWeeklyHours(row.weekly_min_hours);

  if (role === "doctor") {
    const { error } = await admin.from("doctor_accounts").upsert(
      {
        user_id: userId,
        department_id: departmentId,
        designation,
        license_no: licenseNo,
        specialization: toNullableText(row.specialization) ?? designation,
        is_department_head: row.is_department_head ?? false,
        weekly_min_hours: weeklyMinHours,
      },
      { onConflict: "user_id" },
    );
    return error ? "doctor_account_upsert_failed" : null;
  }

  if (role === "nurse") {
    const { error } = await admin.from("nurse_accounts").upsert(
      {
        user_id: userId,
        department_id: departmentId,
        designation,
        license_no: licenseNo,
        weekly_min_hours: weeklyMinHours,
      },
      { onConflict: "user_id" },
    );
    return error ? "nurse_account_upsert_failed" : null;
  }

  if (role === "lab_staff") {
    const { error } = await admin.from("lab_accounts").upsert(
      {
        user_id: userId,
        department_id: departmentId,
        designation,
        license_no: licenseNo,
        weekly_min_hours: weeklyMinHours,
      },
      { onConflict: "user_id" },
    );
    return error ? "lab_account_upsert_failed" : null;
  }

  if (role === "pharmacy_staff") {
    const { error } = await admin.from("pharmacy_accounts").upsert(
      {
        user_id: userId,
        department_id: departmentId,
        designation,
        license_no: licenseNo,
        weekly_min_hours: weeklyMinHours,
      },
      { onConflict: "user_id" },
    );
    return error ? "pharmacy_account_upsert_failed" : null;
  }

  const { error } = await admin.from("admin_accounts").upsert(
    {
      user_id: userId,
      department_id: departmentId,
      designation: designation ?? "Administrator",
      weekly_min_hours: weeklyMinHours,
      can_override_schedule: row.can_override_schedule ?? true,
      sla_approve_hours: normalizeSlaHours(row.sla_approve_hours),
    },
    { onConflict: "user_id" },
  );
  return error ? "admin_account_upsert_failed" : null;
}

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

  const authHeader = req.headers.get("Authorization") ?? "";
  const bearerToken = authHeader.startsWith("Bearer ") ? authHeader.slice(7) : "";
  if (!bearerToken) {
    return jsonResponse({ error: "missing_authorization" }, { status: 401 });
  }

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  const { data: callerAuth, error: callerAuthError } = await admin.auth.getUser(bearerToken);
  if (callerAuthError || !callerAuth.user) {
    return jsonResponse({ error: "unauthorized" }, { status: 401 });
  }

  const callerId = callerAuth.user.id;
  const { data: callerAdminRole, error: callerAdminRoleError } = await admin
    .from("user_role_assignments")
    .select("user_id")
    .eq("user_id", callerId)
    .eq("role", "admin")
    .eq("is_active", true)
    .maybeSingle();

  if (callerAdminRoleError || !callerAdminRole) {
    return jsonResponse({ error: "forbidden" }, { status: 403 });
  }

  let payload: StaffProvisionRequest;
  try {
    payload = await req.json();
  } catch {
    return jsonResponse({ error: "invalid_json" }, { status: 400 });
  }

  const staffRows = payload.staff ?? [];
  if (!Array.isArray(staffRows) || staffRows.length === 0) {
    return jsonResponse({ error: "empty_staff_payload" }, { status: 400 });
  }

  let created = 0;
  const failed: FailedRow[] = [];
  const succeeded: CreatedRow[] = [];

  for (let index = 0; index < staffRows.length; index += 1) {
    const row = staffRows[index];
    const email = (row.email ?? "").trim().toLowerCase();
    const normalizedRole = normalizeRole(row.role ?? "");
    const fullName = toNullableText(row.full_name) ?? email.split("@")[0];

    if (!email || !normalizedRole) {
      failed.push({ index, email, reason: "missing_required_fields" });
      continue;
    }

    if (!ALLOWED_STAFF_ROLES.has(normalizedRole as StaffRole)) {
      failed.push({ index, email, reason: "invalid_role" });
      continue;
    }

    const role = normalizedRole as StaffRole;

    const { data: existingUser } = await admin
      .from("profiles")
      .select("id")
      .eq("email", email)
      .maybeSingle();

    if (existingUser) {
      failed.push({ index, email, reason: "email_already_exists" });
      continue;
    }

    const employeeCode = await generateEmployeeCode(admin, role);
    if (!employeeCode) {
      failed.push({ index, email, reason: "employee_code_series_exhausted" });
      continue;
    }

    // Try sending invite email first. If rate-limited or failed, fall back to
    // generateLink (no email) and return the link for the admin to share manually.
    const inviteOptions = {
      redirectTo: "hms-team7://auth/reset",
      data: { role, employee_code: employeeCode, full_name: fullName },
    };

    let userId: string;
    let emailSent = false;
    let inviteLink = "";

    const { data: inviteData, error: inviteError } = await admin.auth.admin.inviteUserByEmail(
      email,
      inviteOptions,
    );

    if (!inviteError && inviteData.user) {
      userId = inviteData.user.id;
      emailSent = true;
    } else {
      // Email failed (rate limit etc.) — fall back to generateLink
      console.warn(`[staff-provision] inviteUserByEmail failed for ${email}: ${inviteError?.message}. Falling back to generateLink.`);
      const { data: linkData, error: linkError } = await admin.auth.admin.generateLink({
        type: "invite",
        email,
        options: inviteOptions,
      });

      if (linkError || !linkData.user) {
        const detail = linkError?.message ?? "unknown";
        console.error(`[staff-provision] generateLink also failed for ${email}: ${detail}`);
        failed.push({ index, email, reason: `invite_failed: ${detail}` });
        continue;
      }

      userId = linkData.user.id;

      // Exchange the invite token server-side to get an access_token directly.
      // This avoids PKCE code exchange on the mobile client (which has no code_verifier).
      // POST /auth/v1/verify with the hashed_token returns a session as JSON.
      // Exchange the invite token server-side to get an access_token directly.
      // GoTrue v2 POST /auth/v1/verify accepts token_hash for hashed OTP tokens.
      // This returns a session JSON (access_token) instead of redirecting,
      // letting us build a direct hms-team7:// deep link the app handles via implicit flow.
      const hashedToken = linkData.properties?.hashed_token ?? "";
      const actionLink = linkData.properties?.action_link ?? "";

      if (hashedToken) {
        try {
          // Try token_hash first (GoTrue v2 PKCE-aware endpoint)
          let verifyResp = await fetch(`${supabaseUrl}/auth/v1/verify`, {
            method: "POST",
            headers: { "Content-Type": "application/json", "apikey": anonKey },
            body: JSON.stringify({ type: "invite", token_hash: hashedToken }),
          });

          // Fall back to legacy `token` field if token_hash not accepted
          if (!verifyResp.ok) {
            console.warn(`[staff-provision] token_hash verify failed (${verifyResp.status}), trying legacy token field`);
            verifyResp = await fetch(`${supabaseUrl}/auth/v1/verify`, {
              method: "POST",
              headers: { "Content-Type": "application/json", "apikey": anonKey },
              body: JSON.stringify({ type: "invite", token: hashedToken, email }),
            });
          }

          if (verifyResp.ok) {
            const verifyData = await verifyResp.json() as { access_token?: string };
            if (verifyData.access_token) {
              inviteLink = `hms-team7://auth/reset#access_token=${verifyData.access_token}`;
              console.log(`[staff-provision] server-side verify succeeded for ${email}`);
            } else {
              console.warn(`[staff-provision] verify ok but no access_token in response for ${email}`);
            }
          } else {
            const errText = await verifyResp.text();
            console.warn(`[staff-provision] both verify attempts failed for ${email}: ${verifyResp.status} ${errText}`);
          }
        } catch (e) {
          console.warn(`[staff-provision] verify fetch threw: ${e}`);
        }
      }

      // Final fallback: raw Supabase action_link (HTTPS verify URL)
      if (!inviteLink) {
        inviteLink = actionLink;
        console.warn(`[staff-provision] falling back to action_link for ${email}`);
      }
    }

    const { error: profileError } = await admin.from("profiles").upsert(
      { id: userId, email, role, full_name: fullName, is_active: true, is_onboarded: true },
      { onConflict: "id" },
    );
    if (profileError) {
      failed.push({ index, email, reason: "profile_upsert_failed" });
      continue;
    }

    const { error: staffError } = await admin.from("staff_accounts").upsert(
      {
        user_id: userId,
        department_id: toNullableText(row.department_id),
        designation: toNullableText(row.designation),
        employee_code: employeeCode,
        license_no: toNullableText(row.license_no),
      },
      { onConflict: "user_id" },
    );
    if (staffError) {
      failed.push({ index, email, reason: "staff_account_upsert_failed" });
      continue;
    }

    await admin
      .from("user_role_assignments")
      .update({ is_primary: false })
      .eq("user_id", userId)
      .neq("role", role);

    const { error: roleError } = await admin.from("user_role_assignments").upsert(
      { user_id: userId, role, is_primary: true, is_active: true, assigned_by: callerId },
      { onConflict: "user_id,role" },
    );
    if (roleError) {
      failed.push({ index, email, reason: "role_assignment_upsert_failed" });
      continue;
    }

    const roleEntityError = await upsertRoleEntity(admin, role, userId, row);
    if (roleEntityError) {
      failed.push({ index, email, reason: roleEntityError });
      continue;
    }

    await admin.from("staff_invites").insert({
      email,
      role,
      department_id: toNullableText(row.department_id),
      employee_code: employeeCode,
      invite_status: "invited",
      expires_at: new Date(Date.now() + 365 * 24 * 60 * 60 * 1000).toISOString(),
      created_by: callerId,
    });

    succeeded.push({ index, email, employee_code: employeeCode, role, email_sent: emailSent, invite_link: inviteLink });
    created += 1;
  }

  return jsonResponse({
    processed: staffRows.length,
    created,
    failed_count: failed.length,
    failed,
    succeeded,
  });
});
