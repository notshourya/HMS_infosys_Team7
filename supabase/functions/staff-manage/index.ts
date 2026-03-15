import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { handlePreflight, jsonResponse } from "../_shared/cors.ts";

type StaffRole = "doctor" | "nurse" | "lab_staff" | "pharmacy_staff";

const ALLOWED_UPDATE_ROLES = new Set<StaffRole>([
  "doctor",
  "nurse",
  "lab_staff",
  "pharmacy_staff",
]);

function toNullableText(value?: string | null): string | null {
  const normalized = (value ?? "").trim();
  return normalized.length > 0 ? normalized : null;
}

async function verifyAdminCaller(
  admin: ReturnType<typeof createClient>,
  _supabaseUrl: string,
  _anonKey: string,
  bearerToken: string,
): Promise<string | null> {
  const { data: callerAuth, error: callerAuthError } = await admin.auth.getUser(bearerToken);
  if (callerAuthError || !callerAuth.user) return null;

  const callerId = callerAuth.user.id;
  const { data: adminRole, error: adminRoleError } = await admin
    .from("user_role_assignments")
    .select("user_id")
    .eq("user_id", callerId)
    .eq("role", "admin")
    .eq("is_active", true)
    .maybeSingle();

  if (adminRoleError || !adminRole) return null;
  return callerId;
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

  const callerId = await verifyAdminCaller(admin, supabaseUrl, anonKey, bearerToken);
  if (!callerId) {
    return jsonResponse({ error: "forbidden" }, { status: 403 });
  }

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return jsonResponse({ error: "invalid_json" }, { status: 400 });
  }

  const action = body.action as string | undefined;

  // ─── REMOVE ────────────────────────────────────────────────────────────────

  if (action === "remove") {
    const userId = body.user_id as string | undefined;
    if (!userId) {
      return jsonResponse({ error: "missing_user_id" }, { status: 400 });
    }

    // Determine role so we can delete from the correct role table
    const { data: profileData } = await admin
      .from("profiles")
      .select("role")
      .eq("id", userId)
      .maybeSingle();

    const role = profileData?.role as string | undefined;

    // Delete from role-specific account table
    if (role === "doctor") {
      await admin.from("doctor_accounts").delete().eq("user_id", userId);
    } else if (role === "nurse") {
      await admin.from("nurse_accounts").delete().eq("user_id", userId);
    } else if (role === "lab_staff") {
      await admin.from("lab_accounts").delete().eq("user_id", userId);
    } else if (role === "pharmacy_staff") {
      await admin.from("pharmacy_accounts").delete().eq("user_id", userId);
    } else if (role === "admin") {
      await admin.from("admin_accounts").delete().eq("user_id", userId);
    }

    // Delete shared tables
    await admin.from("staff_accounts").delete().eq("user_id", userId);
    await admin.from("user_role_assignments").delete().eq("user_id", userId);
    await admin.from("staff_invites").delete().eq("email",
      (await admin.from("profiles").select("email").eq("id", userId).maybeSingle()).data?.email ?? ""
    );

    // Delete profile row
    const { error: profileError } = await admin
      .from("profiles")
      .delete()
      .eq("id", userId);

    if (profileError) {
      console.error("[staff-manage/remove] profile delete failed:", profileError);
      return jsonResponse({ error: "profile_delete_failed" }, { status: 500 });
    }

    // Delete the auth user — this is the source of truth
    const { error: authError } = await admin.auth.admin.deleteUser(userId);
    if (authError) {
      console.error("[staff-manage/remove] auth user delete failed:", authError);
      return jsonResponse({ error: "auth_delete_failed" }, { status: 500 });
    }

    return jsonResponse({ success: true });
  }

  // ─── UPDATE ────────────────────────────────────────────────────────────────

  if (action === "update") {
    const userId = body.user_id as string | undefined;
    const role = (body.role as string | undefined)?.trim().toLowerCase();

    if (!userId || !role) {
      return jsonResponse({ error: "missing_required_fields" }, { status: 400 });
    }

    if (!ALLOWED_UPDATE_ROLES.has(role as StaffRole)) {
      return jsonResponse({ error: "invalid_role" }, { status: 400 });
    }

    const fullName = toNullableText(body.full_name as string);
    const designation = toNullableText(body.designation as string);
    const licenseNo = toNullableText(body.license_no as string);
    const specialization = toNullableText(body.specialization as string);
    const departmentId = toNullableText(body.department_id as string);

    // Update profile
    if (fullName) {
      const { error } = await admin
        .from("profiles")
        .update({ full_name: fullName })
        .eq("id", userId);
      if (error) {
        console.error("[staff-manage/update] profile update failed:", error);
        return jsonResponse({ error: "profile_update_failed" }, { status: 500 });
      }
    }

    // Update staff_accounts (shared fields — keep in sync for backward compat)
    const staffUpdate: Record<string, unknown> = {};
    if (designation !== undefined) staffUpdate.designation = designation;
    if (licenseNo !== undefined) staffUpdate.license_no = licenseNo;
    if (departmentId !== undefined) staffUpdate.department_id = departmentId;

    if (Object.keys(staffUpdate).length > 0) {
      const { error } = await admin
        .from("staff_accounts")
        .update(staffUpdate)
        .eq("user_id", userId);
      if (error) {
        // Non-fatal: staff_accounts may not exist for all users — log but continue.
        console.warn("[staff-manage/update] staff_accounts update warning:", error);
      }
    }

    // Update role-specific table — return an error if this fails so the app
    // knows the update was not fully applied.
    if (role === "doctor") {
      const doctorUpdate: Record<string, unknown> = {};
      if (designation !== undefined) doctorUpdate.designation = designation;
      if (licenseNo !== undefined) doctorUpdate.license_no = licenseNo;
      if (departmentId !== undefined) doctorUpdate.department_id = departmentId;
      if (specialization !== undefined) doctorUpdate.specialization = specialization;

      if (Object.keys(doctorUpdate).length > 0) {
        const { error } = await admin
          .from("doctor_accounts")
          .update(doctorUpdate)
          .eq("user_id", userId);
        if (error) {
          console.error("[staff-manage/update] doctor_accounts update failed:", error);
          return jsonResponse({ error: "doctor_account_update_failed" }, { status: 500 });
        }
      }
    } else if (role === "nurse") {
      const nurseUpdate: Record<string, unknown> = {};
      if (designation !== undefined) nurseUpdate.designation = designation;
      if (licenseNo !== undefined) nurseUpdate.license_no = licenseNo;
      if (departmentId !== undefined) nurseUpdate.department_id = departmentId;

      if (Object.keys(nurseUpdate).length > 0) {
        const { error } = await admin
          .from("nurse_accounts")
          .update(nurseUpdate)
          .eq("user_id", userId);
        if (error) {
          console.error("[staff-manage/update] nurse_accounts update failed:", error);
          return jsonResponse({ error: "nurse_account_update_failed" }, { status: 500 });
        }
      }
    } else if (role === "lab_staff") {
      const labUpdate: Record<string, unknown> = {};
      if (designation !== undefined) labUpdate.designation = designation;
      if (licenseNo !== undefined) labUpdate.license_no = licenseNo;
      if (departmentId !== undefined) labUpdate.department_id = departmentId; // FIX: was missing

      if (Object.keys(labUpdate).length > 0) {
        const { error } = await admin
          .from("lab_accounts")
          .update(labUpdate)
          .eq("user_id", userId);
        if (error) {
          console.error("[staff-manage/update] lab_accounts update failed:", error);
          return jsonResponse({ error: "lab_account_update_failed" }, { status: 500 });
        }
      }
    } else if (role === "pharmacy_staff") {
      const pharmUpdate: Record<string, unknown> = {};
      if (designation !== undefined) pharmUpdate.designation = designation;
      if (licenseNo !== undefined) pharmUpdate.license_no = licenseNo;
      if (departmentId !== undefined) pharmUpdate.department_id = departmentId; // FIX: was missing

      if (Object.keys(pharmUpdate).length > 0) {
        const { error } = await admin
          .from("pharmacy_accounts")
          .update(pharmUpdate)
          .eq("user_id", userId);
        if (error) {
          console.error("[staff-manage/update] pharmacy_accounts update failed:", error);
          return jsonResponse({ error: "pharmacy_account_update_failed" }, { status: 500 });
        }
      }
    }

    return jsonResponse({ success: true });
  }

  return jsonResponse({ error: "unknown_action" }, { status: 400 });
});
