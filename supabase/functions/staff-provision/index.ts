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

const ROLE_DISPLAY: Record<StaffRole, string> = {
  doctor: "Doctor",
  nurse: "Nurse",
  lab_staff: "Lab Staff",
  pharmacy_staff: "Pharmacy Staff",
  admin: "Administrator",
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

function generatePassword(): string {
  const upper = "ABCDEFGHJKLMNPQRSTUVWXYZ";
  const lower = "abcdefghjkmnpqrstuvwxyz";
  const digits = "23456789";
  const special = "@#$!";

  const rand = (chars: string) => chars[Math.floor(Math.random() * chars.length)];

  const parts = [
    rand(upper), rand(upper),
    rand(lower), rand(lower),
    rand(digits), rand(digits),
    rand(special),
    rand(upper + lower + digits),
  ];

  for (let i = parts.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [parts[i], parts[j]] = [parts[j], parts[i]];
  }

  return parts.join("");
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

async function sendWelcomeEmail(
  resendKey: string,
  email: string,
  fullName: string,
  employeeCode: string,
  password: string,
  role: StaffRole,
): Promise<boolean> {
  const roleDisplay = ROLE_DISPLAY[role];

  const html = `
    <div style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif; max-width: 560px; margin: 0 auto; padding: 40px 20px; background: #f8f9fa;">
      <div style="background: white; border-radius: 16px; padding: 40px; box-shadow: 0 2px 8px rgba(0,0,0,0.08);">
        <div style="text-align: center; margin-bottom: 32px;">
          <h1 style="margin: 0; font-size: 24px; font-weight: 700; color: #0f172a;">Welcome to HMS</h1>
          <p style="margin: 8px 0 0; color: #64748b; font-size: 15px;">Your staff account has been created</p>
        </div>
        <p style="color: #334155; font-size: 15px; line-height: 1.6; margin: 0 0 24px;">
          Hi <strong>${fullName}</strong>, your <strong>${roleDisplay}</strong> account is ready. Use the credentials below to sign in to the HMS app.
        </p>
        <div style="background: #f1f5f9; border-radius: 12px; padding: 24px; margin-bottom: 24px;">
          <div style="margin-bottom: 16px;">
            <p style="margin: 0 0 4px; font-size: 12px; font-weight: 600; color: #94a3b8; text-transform: uppercase; letter-spacing: 0.05em;">Employee ID</p>
            <p style="margin: 0; font-size: 28px; font-weight: 700; color: #0f172a; letter-spacing: 0.12em;">${employeeCode}</p>
          </div>
          <div>
            <p style="margin: 0 0 4px; font-size: 12px; font-weight: 600; color: #94a3b8; text-transform: uppercase; letter-spacing: 0.05em;">Temporary Password</p>
            <p style="margin: 0; font-size: 20px; font-weight: 700; color: #0f172a; font-family: 'Courier New', monospace; letter-spacing: 0.05em;">${password}</p>
          </div>
        </div>
        <p style="color: #64748b; font-size: 13px; line-height: 1.6; margin: 0 0 8px;">
          ⚠️ You can change your password anytime from <strong>Settings</strong> in the app.
        </p>
        <p style="color: #64748b; font-size: 13px; line-height: 1.6; margin: 0;">
          🔒 Keep these credentials secure. Do not share them with anyone.
        </p>
      </div>
      <p style="text-align: center; color: #94a3b8; font-size: 12px; margin-top: 24px;">Hospital Management System · Confidential</p>
    </div>
  `;

  const res = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${resendKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      from: "HMS <onboarding@resend.dev>",
      to: email,
      subject: `Your HMS credentials — Employee ID ${employeeCode}`,
      html,
    }),
  });

  if (!res.ok) {
    const body = await res.text().catch(() => "<unreadable>");
    console.error(`[Resend] Failed to send email to ${email}. HTTP ${res.status}: ${body}`);
  }

  return res.ok;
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
  const resendKey = Deno.env.get("RESEND_API_KEY") ?? "";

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

    const tempPassword = generatePassword();

    const { data: userData, error: createUserError } = await admin.auth.admin.createUser({
      email,
      password: tempPassword,
      email_confirm: true,
      user_metadata: { role, employee_code: employeeCode, full_name: fullName },
    });

    if (createUserError || !userData.user) {
      failed.push({ index, email, reason: "user_creation_failed" });
      continue;
    }

    const userId = userData.user.id;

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

    let emailSent = false;
    if (resendKey) {
      emailSent = await sendWelcomeEmail(resendKey, email, fullName, employeeCode, tempPassword, role);
    }

    await admin.from("staff_invites").insert({
      email,
      role,
      department_id: toNullableText(row.department_id),
      employee_code: employeeCode,
      invite_status: "provisioned",
      expires_at: new Date(Date.now() + 365 * 24 * 60 * 60 * 1000).toISOString(),
      created_by: callerId,
    });

    succeeded.push({ index, email, employee_code: employeeCode, role, email_sent: emailSent });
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
