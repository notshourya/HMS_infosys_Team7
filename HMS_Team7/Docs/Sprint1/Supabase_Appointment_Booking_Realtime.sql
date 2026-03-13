-- HMS Sprint 1: Realtime appointment booking hardening
-- Run this in Supabase SQL editor (single script).

create extension if not exists btree_gist;

-- Fast lookups for booking + upcoming views
create index if not exists idx_appointments_doctor_starts_at
on public.appointments (doctor_id, starts_at);

create index if not exists idx_appointments_patient_starts_at
on public.appointments (patient_id, starts_at);

create index if not exists idx_doctor_availability_doctor_time
on public.doctor_availability (doctor_id, start_time, end_time);

-- Prevent double-booking for a doctor in overlapping windows (active bookings only)
do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'appointments_doctor_no_overlap'
      and connamespace = 'public'::regnamespace
  ) then
    alter table public.appointments
      add constraint appointments_doctor_no_overlap
      exclude using gist (
        doctor_id with =,
        tstzrange(starts_at, ends_at, '[)') with &&
      )
      where (status = 'booked');
  end if;
end $$;

-- Allow authenticated users to discover active doctor profiles for booking screens
drop policy if exists profiles_select_active_staff on public.profiles;
create policy profiles_select_active_staff on public.profiles
for select
using (
  auth.uid() is not null
  and role <> 'patient'
  and is_active = true
);

-- Allow authenticated users to read staff metadata for active doctors
drop policy if exists staff_accounts_select_active_doctors on public.staff_accounts;
create policy staff_accounts_select_active_doctors on public.staff_accounts
for select
using (
  auth.uid() is not null
  and exists (
    select 1
    from public.profiles p
    where p.id = staff_accounts.user_id
      and p.role = 'doctor'
      and p.is_active = true
  )
);

-- Atomic booking RPC to avoid race conditions from client-side inserts
create or replace function public.book_appointment(
  p_doctor_id uuid,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_reason text default null,
  p_notes text default null
)
returns public.appointments
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient_id uuid := auth.uid();
  v_row public.appointments;
  v_patient_role public.app_role;
  v_doctor_role public.app_role;
  v_doctor_active boolean;
begin
  if v_patient_id is null then
    raise exception 'not_authenticated';
  end if;

  if p_ends_at <= p_starts_at then
    raise exception 'invalid_time_window';
  end if;

  select role into v_patient_role
  from public.profiles
  where id = v_patient_id;

  if v_patient_role <> 'patient' then
    raise exception 'only_patients_can_book';
  end if;

  select role, is_active into v_doctor_role, v_doctor_active
  from public.profiles
  where id = p_doctor_id;

  if v_doctor_role <> 'doctor' or coalesce(v_doctor_active, false) = false then
    raise exception 'invalid_doctor';
  end if;

  if not exists (
    select 1
    from public.doctor_availability da
    where da.doctor_id = p_doctor_id
      and da.status = 'available'
      and p_starts_at >= da.start_time
      and p_ends_at <= da.end_time
  ) then
    raise exception 'doctor_not_available';
  end if;

  if exists (
    select 1
    from public.appointments a
    where a.doctor_id = p_doctor_id
      and a.status = 'booked'
      and tstzrange(a.starts_at, a.ends_at, '[)') && tstzrange(p_starts_at, p_ends_at, '[)')
  ) then
    raise exception 'slot_conflict';
  end if;

  insert into public.appointments (
    patient_id,
    doctor_id,
    starts_at,
    ends_at,
    status,
    reason,
    notes,
    created_by
  ) values (
    v_patient_id,
    p_doctor_id,
    p_starts_at,
    p_ends_at,
    'booked',
    p_reason,
    p_notes,
    v_patient_id
  )
  returning * into v_row;

  return v_row;
end;
$$;

grant execute on function public.book_appointment(uuid, timestamptz, timestamptz, text, text) to authenticated;
