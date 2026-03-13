# HMS Supabase Edge Functions

This folder contains backend endpoints for employee-code staff auth and admin provisioning.

## Migration First

Apply the role/entity migration before deploying functions:

`supabase/migrations/20260312150000_role_entity_refactor.sql`

This migration adds:

- `user_role_assignments` (role source of truth)
- `doctor_accounts`
- `nurse_accounts`
- `lab_accounts`
- `pharmacy_accounts`
- `admin_accounts`

## Functions

- `staff-login`
  - Input: `employee_code`, `password`
  - Output: access token + role/profile metadata
  - Purpose: resolve employee code -> email -> password sign-in, then fetch staff role from `user_role_assignments`

- `staff-forgot-password`
  - Input: `employee_code`, `redirect_to` (optional)
  - Output: `{ ok: true }`
  - Purpose: resolve employee code and trigger Supabase Auth reset email

- `staff-provision`
  - Auth required: `Authorization: Bearer <admin access token>`
  - Input: bulk `staff` array
  - Purpose: invite users, upsert `profiles`, `staff_accounts`, `user_role_assignments`, role-entity table, and `staff_invites`

## Required Environment Variables

Supabase hosted functions already provide these; define them for local testing if needed.

- `SUPABASE_URL`
- `SUPABASE_ANON_KEY`
- `SUPABASE_SERVICE_ROLE_KEY`

## Local Run

```bash
supabase functions serve staff-login --env-file supabase/functions/.env.local
supabase functions serve staff-forgot-password --env-file supabase/functions/.env.local
supabase functions serve staff-provision --env-file supabase/functions/.env.local
```

## Deploy

```bash
supabase functions deploy staff-login
supabase functions deploy staff-forgot-password
supabase functions deploy staff-provision
```

## Sample Payloads

### staff-login

```json
{
  "employee_code": "DOC_1024",
  "password": "StrongPass#123"
}
```

### staff-forgot-password

```json
{
  "employee_code": "DOC_1024",
  "redirect_to": "hms-team7://auth/reset"
}
```

### staff-provision

```json
{
  "redirect_to": "hms-team7://auth/callback",
  "staff": [
    {
      "email": "doctor1@hospital.com",
      "employee_code": "DOC_1001",
      "role": "doctor",
      "full_name": "Dr Jane Smith",
      "department_id": "00000000-0000-0000-0000-000000000000",
      "designation": "Senior Consultant",
      "license_no": "MED-12345"
    }
  ]
}
```
