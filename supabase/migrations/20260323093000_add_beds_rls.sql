-- Ensure nurse/doctor/admin users can read and maintain bed availability data.
-- This fixes empty bed lists in the app when rows exist but are hidden by RLS.

alter table if exists public.beds enable row level security;
alter table if exists public.bed_assignments enable row level security;

-- Beds: SELECT
drop policy if exists beds_select_staff on public.beds;
create policy beds_select_staff
on public.beds
for select
to authenticated
using (
  exists (
    select 1
    from public.user_role_assignments ura
    where ura.user_id = auth.uid()
      and ura.is_active = true
      and ura.role in (
        'nurse'::public.app_role,
        'doctor'::public.app_role,
        'admin'::public.app_role
      )
  )
);

-- Beds: UPDATE (used by nurse bed status editor)
drop policy if exists beds_update_staff on public.beds;
create policy beds_update_staff
on public.beds
for update
to authenticated
using (
  exists (
    select 1
    from public.user_role_assignments ura
    where ura.user_id = auth.uid()
      and ura.is_active = true
      and ura.role in (
        'nurse'::public.app_role,
        'doctor'::public.app_role,
        'admin'::public.app_role
      )
  )
)
with check (
  exists (
    select 1
    from public.user_role_assignments ura
    where ura.user_id = auth.uid()
      and ura.is_active = true
      and ura.role in (
        'nurse'::public.app_role,
        'doctor'::public.app_role,
        'admin'::public.app_role
      )
  )
);

-- Bed assignments: SELECT
drop policy if exists bed_assignments_select_staff on public.bed_assignments;
create policy bed_assignments_select_staff
on public.bed_assignments
for select
to authenticated
using (
  exists (
    select 1
    from public.user_role_assignments ura
    where ura.user_id = auth.uid()
      and ura.is_active = true
      and ura.role in (
        'nurse'::public.app_role,
        'doctor'::public.app_role,
        'admin'::public.app_role
      )
  )
);

-- Bed assignments: INSERT
drop policy if exists bed_assignments_insert_staff on public.bed_assignments;
create policy bed_assignments_insert_staff
on public.bed_assignments
for insert
to authenticated
with check (
  exists (
    select 1
    from public.user_role_assignments ura
    where ura.user_id = auth.uid()
      and ura.is_active = true
      and ura.role in (
        'nurse'::public.app_role,
        'doctor'::public.app_role,
        'admin'::public.app_role
      )
  )
  and (assigned_by is null or assigned_by = auth.uid())
);

-- Bed assignments: UPDATE (release flow sets released_at)
drop policy if exists bed_assignments_update_staff on public.bed_assignments;
create policy bed_assignments_update_staff
on public.bed_assignments
for update
to authenticated
using (
  exists (
    select 1
    from public.user_role_assignments ura
    where ura.user_id = auth.uid()
      and ura.is_active = true
      and ura.role in (
        'nurse'::public.app_role,
        'doctor'::public.app_role,
        'admin'::public.app_role
      )
  )
)
with check (
  exists (
    select 1
    from public.user_role_assignments ura
    where ura.user_id = auth.uid()
      and ura.is_active = true
      and ura.role in (
        'nurse'::public.app_role,
        'doctor'::public.app_role,
        'admin'::public.app_role
      )
  )
);
