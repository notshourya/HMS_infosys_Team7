import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { handlePreflight, jsonResponse } from "../_shared/cors.ts";

type StaffRole = "admin" | "doctor" | "nurse" | "lab_staff" | "pharmacy_staff";

type StaffProvisionRow = {
  email?: string;
  employee_code?: string;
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
  redirect_to?: string;
};

type FailedRow = {
  index: number;
  employee_code: string;
  email: string;
  reason: string;
};

const EMPLOYEE_CODE_REGEX = /^[A-Za-z0-9_-]{4,40}$/;
const ALLOWED_STAFF_ROLES = new Set<StaffRole>([
  "admin",
  "doctor",
  "nurse",
  "lab_staff",
  "pharmacy_staff",
]);
const DEFAULT_INVITE_REDIRECT = "hms-team7://auth/callback";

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

  const callerClient = createClient(supabaseUrl, anonKey, {
    global: {
      headers: {
        Authorization: `Bearer ${bearerToken}`,
      },
    },
    auth: { autoRefreshToken: false, persistSession: false },
  });

  const { data: callerAuth, error: callerAuthError } = await callerClient.auth.getUser();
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

  const redirectTo = (payload.redirect_to ?? "").trim() || DEFAULT_INVITE_REDIRECT;

  let created = 0;
  const failed: FailedRow[] = [];

  for (let index = 0; index < staffRows.length; index += 1) {
    const row = staffRows[index];
    const email = (row.email ?? "").trim().toLowerCase();
    const employeeCode = (row.employee_code ?? "").trim();
    const normalizedRole = normalizeRole(row.role ?? "");
    const fullName = toNullableText(row.full_name);

    if (!email || !employeeCode || !normalizedRole) {
      failed.push({ index, employee_code: employeeCode, email, reason: "missing_required_fields" });
      continue;
    }
    if (!EMPLOYEE_CODE_REGEX.test(employeeCode)) {
      failed.push({ index, employee_code: employeeCode, email, reason: "invalid_employee_code" });
      continue;
    }
    if (!ALLOWED_STAFF_ROLES.has(normalizedRole as StaffRole)) {
      failed.push({ index, employee_code: employeeCode, email, reason: "invalid_role" });
      continue;
    }

    const role = normalizedRole as StaffRole;

    const { data: existingEmployee, error: existingEmployeeError } = await admin
      .from("staff_accounts")
      .select("user_id")
      .ilike("employee_code", employeeCode)
      .maybeSingle();

    if (existingEmployeeError) {
      failed.push({ index, employee_code: employeeCode, email, reason: "employee_lookup_failed" });
      continue;
    }
    if (existingEmployee) {
      failed.push({ index, employee_code: employeeCode, email, reason: "employee_code_exists" });
      continue;
    }

    const { data: inviteData, error: inviteError } = await admin.auth.admin.inviteUserByEmail(email, {
      redirectTo,
      data: {
        role,
        employee_code: employeeCode,
        full_name: fullName,
      },
    });

    if (inviteError || !inviteData.user) {
      failed.push({ index, employee_code: employeeCode, email, reason: "invite_failed" });
      continue;
    }

    const userId = inviteData.user.id;

    const { error: profileUpsertError } = await admin
      .from("profiles")
      .upsert(
        {
          id: userId,
          email,
          role,
          full_name: fullName,
          is_active: true,
          is_onboarded: true,
        },
        { onConflict: "id" },
      );

    if (profileUpsertError) {
      failed.push({ index, employee_code: employeeCode, email, reason: "profile_upsert_failed" });
      continue;
    }

    const { error: staffAccountUpsertError } = await admin
      .from("staff_accounts")
      .upsert(
        {
          user_id: userId,
          department_id: toNullableText(row.department_id),
          designation: toNullableText(row.designation),
          employee_code: employeeCode,
          license_no: toNullableText(row.license_no),
        },
        { onConflict: "user_id" },
      );

    if (staffAccountUpsertError) {
      failed.push({ index, employee_code: employeeCode, email, reason: "staff_account_upsert_failed" });
      continue;
    }

    const { error: demoteOtherPrimaryRolesError } = await admin
      .from("user_role_assignments")
      .update({ is_primary: false })
      .eq("user_id", userId)
      .neq("role", role);

    if (demoteOtherPrimaryRolesError) {
      failed.push({ index, employee_code: employeeCode, email, reason: "role_assignment_demote_failed" });
      continue;
    }

    const { error: roleAssignmentUpsertError } = await admin
      .from("user_role_assignments")
      .upsert(
        {
          user_id: userId,
          role,
          is_primary: true,
          is_active: true,
          assigned_by: callerId,
        },
        { onConflict: "user_id,role" },
      );

    if (roleAssignmentUpsertError) {
      failed.push({ index, employee_code: employeeCode, email, reason: "role_assignment_upsert_failed" });
      continue;
    }

    const roleEntityError = await upsertRoleEntity(admin, role, userId, row);
    if (roleEntityError) {
      failed.push({ index, employee_code: employeeCode, email, reason: roleEntityError });
      continue;
    }

    const { error: inviteLogError } = await admin.from("staff_invites").insert({
      email,
      role,
      department_id: toNullableText(row.department_id),
      employee_code: employeeCode,
      invite_status: "sent",
      expires_at: new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString(),
      created_by: callerId,
    });

    if (inviteLogError) {
      failed.push({ index, employee_code: employeeCode, email, reason: "staff_invite_log_failed" });
      continue;
    }

    created += 1;
  }

  return jsonResponse({
    processed: staffRows.length,
    created,
    failed_count: failed.length,
    failed,
  });
});
