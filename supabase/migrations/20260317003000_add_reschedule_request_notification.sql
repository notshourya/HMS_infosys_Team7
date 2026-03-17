do $$
begin
  alter type public.notification_type add value if not exists 'appointment_reschedule_requested';
exception
  when duplicate_object then null;
end $$;

create or replace function public.request_appointment_reschedule(
  p_appointment_id uuid,
  p_doctor_name    text default null,
  p_reason         text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_caller_id     uuid := auth.uid();
  v_appt          public.appointments;
  v_doctor_name   text;
  v_reason_suffix text := '';
begin
  select * into v_appt
  from public.appointments
  where id = p_appointment_id
  for update;

  if not found then
    raise exception 'appointment_not_found';
  end if;

  if v_appt.doctor_id <> v_caller_id then
    raise exception 'forbidden';
  end if;

  if v_appt.status not in (
    'pending'::public.appointment_status,
    'booked'::public.appointment_status,
    'confirmed'::public.appointment_status,
    'in_progress'::public.appointment_status,
    'follow_up_pending'::public.appointment_status,
    'rescheduled'::public.appointment_status
  ) then
    raise exception 'appointment_not_reschedulable';
  end if;

  v_doctor_name := coalesce(nullif(trim(p_doctor_name), ''), 'Your doctor');
  if left(lower(v_doctor_name), 3) <> 'dr.' then
    v_doctor_name := 'Dr. ' || v_doctor_name;
  end if;

  if nullif(trim(p_reason), '') is not null then
    v_reason_suffix := ' Reason: ' || trim(p_reason);
  end if;

  insert into public.in_app_notifications (user_id, type, title, body, payload)
  values (
    v_appt.patient_id,
    'appointment_reschedule_requested',
    'Reschedule Request',
    v_doctor_name || ' is requesting to reschedule your appointment.' || v_reason_suffix,
    jsonb_build_object(
      'appointment_id', p_appointment_id,
      'doctor_id', v_appt.doctor_id
    )
  );
end;
$$;

grant execute on function public.request_appointment_reschedule(uuid, text, text) to authenticated;
