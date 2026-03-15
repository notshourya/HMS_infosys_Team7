-- Fix: allow rescheduling an appointment that is already in 'rescheduled' status.
-- Previously only 'confirmed' and 'pending' were allowed, so a patient who had
-- already rescheduled once would get 'appointment_not_reschedulable' on a 2nd attempt.

create or replace function public.reschedule_appointment(
  p_appointment_id uuid,
  p_new_slot_id    uuid,
  p_reason         text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_caller_id uuid := auth.uid();
  v_appt      public.appointments;
  v_new_slot  public.doctor_slots;
begin
  select * into v_appt
  from public.appointments
  where id = p_appointment_id
  for update;

  if not found then raise exception 'appointment_not_found'; end if;

  if v_appt.patient_id <> v_caller_id and v_appt.doctor_id <> v_caller_id then
    raise exception 'forbidden';
  end if;

  -- Allow confirmed, pending, OR previously rescheduled appointments
  if v_appt.status not in (
    'confirmed'::public.appointment_status,
    'pending'::public.appointment_status,
    'rescheduled'::public.appointment_status
  ) then
    raise exception 'appointment_not_reschedulable';
  end if;

  -- 12-hour notice (only applies when starts_at is known)
  if v_appt.starts_at is not null and v_appt.starts_at - now() < interval '12 hours' then
    raise exception 'reschedule_too_late';
  end if;

  -- Lock new slot
  select * into v_new_slot
  from public.doctor_slots
  where id = p_new_slot_id
  for update;

  if not found then raise exception 'new_slot_not_found'; end if;
  if v_new_slot.status <> 'available' then raise exception 'new_slot_not_available'; end if;
  if v_new_slot.doctor_id <> v_appt.doctor_id then raise exception 'slot_doctor_mismatch'; end if;

  -- Free old slot only if the appointment was linked to one
  if v_appt.slot_id is not null then
    update public.doctor_slots
    set status = 'available', updated_at = now()
    where id = v_appt.slot_id;
  end if;

  -- Book new slot
  update public.doctor_slots
  set status = 'booked', updated_at = now()
  where id = p_new_slot_id;

  -- Update appointment
  update public.appointments
  set slot_id    = p_new_slot_id,
      starts_at  = (v_new_slot.slot_date + v_new_slot.start_time)::timestamptz,
      ends_at    = (v_new_slot.slot_date + v_new_slot.end_time)::timestamptz,
      status     = 'rescheduled'::public.appointment_status,
      notes      = coalesce(p_reason, notes),
      updated_at = now()
  where id = p_appointment_id;

  -- Notify both parties
  insert into public.in_app_notifications (user_id, type, title, body, payload)
  values
    (v_appt.patient_id, 'appointment_rescheduled', 'Appointment Rescheduled',
     'Your appointment has been moved to ' ||
       to_char(v_new_slot.slot_date, 'Mon DD') || ' at ' ||
       to_char(v_new_slot.start_time, 'HH12:MI AM'),
     jsonb_build_object('appointment_id', p_appointment_id, 'slot_id', p_new_slot_id)),
    (v_appt.doctor_id, 'appointment_rescheduled', 'Appointment Rescheduled',
     'An appointment has been moved to ' ||
       to_char(v_new_slot.slot_date, 'Mon DD') || ' at ' ||
       to_char(v_new_slot.start_time, 'HH12:MI AM'),
     jsonb_build_object('appointment_id', p_appointment_id, 'slot_id', p_new_slot_id));
end;
$$;

grant execute on function public.reschedule_appointment(uuid, uuid, text) to authenticated;
