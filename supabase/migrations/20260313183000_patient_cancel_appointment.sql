-- Patient appointment cancellation API.
-- Provides a constrained RPC so cancellation rules are enforced server-side.

create or replace function public.cancel_appointment(
  p_appointment_id uuid,
  p_reason text default null
)
returns public.appointments
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient_id uuid := auth.uid();
  v_patient_role public.app_role;
  v_row public.appointments;
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
begin
  if v_patient_id is null then
    raise exception 'not_authenticated';
  end if;

  select role into v_patient_role
  from public.profiles
  where id = v_patient_id;

  if v_patient_role <> 'patient'::public.app_role then
    raise exception 'only_patients_can_cancel';
  end if;

  select *
  into v_row
  from public.appointments
  where id = p_appointment_id
    and patient_id = v_patient_id
  for update;

  if not found then
    raise exception 'appointment_not_found';
  end if;

  if v_row.starts_at <= now() then
    raise exception 'appointment_in_past';
  end if;

  if v_row.status not in ('booked'::public.appointment_status, 'rescheduled'::public.appointment_status) then
    raise exception 'appointment_not_cancellable';
  end if;

  update public.appointments
  set
    status = 'cancelled'::public.appointment_status,
    notes = coalesce(v_reason, notes),
    updated_at = now()
  where id = v_row.id
  returning * into v_row;

  return v_row;
end;
$$;

grant execute on function public.cancel_appointment(uuid, text) to authenticated;
