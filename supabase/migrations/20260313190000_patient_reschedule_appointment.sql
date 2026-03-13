-- Patient appointment reschedule API.
-- Atomically marks original appointment as rescheduled and creates a new booked slot.

create or replace function public.reschedule_appointment(
  p_original_appointment_id uuid,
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
  v_patient_role public.app_role;
  v_doctor_role public.app_role;
  v_doctor_active boolean;
  v_original public.appointments;
  v_new public.appointments;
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

  if v_patient_role <> 'patient'::public.app_role then
    raise exception 'only_patients_can_reschedule';
  end if;

  select role, is_active into v_doctor_role, v_doctor_active
  from public.profiles
  where id = p_doctor_id;

  if v_doctor_role <> 'doctor'::public.app_role or coalesce(v_doctor_active, false) = false then
    raise exception 'invalid_doctor';
  end if;

  select *
  into v_original
  from public.appointments
  where id = p_original_appointment_id
    and patient_id = v_patient_id
  for update;

  if not found then
    raise exception 'original_appointment_not_found';
  end if;

  if v_original.starts_at <= now() then
    raise exception 'original_appointment_in_past';
  end if;

  if v_original.status not in ('booked'::public.appointment_status, 'rescheduled'::public.appointment_status) then
    raise exception 'original_appointment_not_reschedulable';
  end if;

  if not exists (
    select 1
    from public.doctor_availability da
    where da.doctor_id = p_doctor_id
      and da.status = 'available'::public.availability_status
      and p_starts_at >= da.start_time
      and p_ends_at <= da.end_time
  ) then
    raise exception 'doctor_not_available';
  end if;

  if exists (
    select 1
    from public.appointments a
    where a.doctor_id = p_doctor_id
      and a.status = 'booked'::public.appointment_status
      and a.id <> p_original_appointment_id
      and tstzrange(a.starts_at, a.ends_at, '[)') && tstzrange(p_starts_at, p_ends_at, '[)')
  ) then
    raise exception 'slot_conflict';
  end if;

  update public.appointments
  set
    status = 'rescheduled'::public.appointment_status,
    updated_at = now(),
    notes = coalesce(nullif(trim(coalesce(p_notes, '')), ''), notes)
  where id = v_original.id;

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
    'booked'::public.appointment_status,
    p_reason,
    p_notes,
    v_patient_id
  )
  returning * into v_new;

  return v_new;
end;
$$;

grant execute on function public.reschedule_appointment(uuid, uuid, timestamptz, timestamptz, text, text) to authenticated;
