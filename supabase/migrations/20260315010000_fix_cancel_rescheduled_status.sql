-- Fix: allow cancelling an appointment that is in 'rescheduled' or 'follow_up_pending' status.
-- Previously only 'confirmed' and 'pending' were allowed, so a rescheduled appointment
-- could not be cancelled.

create or replace function public.cancel_appointment(
  p_appointment_id uuid,
  p_reason         text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_caller_id  uuid := auth.uid();
  v_appt       public.appointments;
  v_other_user uuid;
  v_notif_type public.notification_type;
begin
  select * into v_appt
  from public.appointments
  where id = p_appointment_id
  for update;

  if not found then
    raise exception 'appointment_not_found';
  end if;

  -- Only patient or the doctor on the appointment may cancel
  if v_appt.patient_id <> v_caller_id and v_appt.doctor_id <> v_caller_id then
    raise exception 'forbidden';
  end if;

  -- Allow cancelling confirmed, pending, rescheduled, or follow-up-pending appointments
  if v_appt.status not in (
    'confirmed'::public.appointment_status,
    'pending'::public.appointment_status,
    'rescheduled'::public.appointment_status,
    'follow_up_pending'::public.appointment_status
  ) then
    raise exception 'appointment_not_cancellable';
  end if;

  -- 12-hour notice check for patients only (skip if starts_at unknown)
  if v_appt.patient_id = v_caller_id
     and v_appt.starts_at is not null
     and v_appt.starts_at - now() < interval '12 hours' then
    raise exception 'cancellation_too_late';
  end if;

  -- Update appointment
  update public.appointments
  set status     = 'cancelled'::public.appointment_status,
      notes      = coalesce(p_reason, notes),
      updated_at = now()
  where id = p_appointment_id;

  -- Free the slot
  if v_appt.slot_id is not null then
    update public.doctor_slots
    set status = 'available', updated_at = now()
    where id = v_appt.slot_id;
  end if;

  -- Notify the other party
  v_other_user := case when v_caller_id = v_appt.patient_id
                    then v_appt.doctor_id
                    else v_appt.patient_id end;
  v_notif_type := 'appointment_cancelled';

  insert into public.in_app_notifications
    (user_id, type, title, body, payload)
  values (
    v_other_user,
    v_notif_type,
    'Appointment Cancelled',
    'An appointment has been cancelled' ||
      coalesce(': ' || p_reason, '.'),
    jsonb_build_object('appointment_id', p_appointment_id)
  );
end;
$$;

grant execute on function public.cancel_appointment(uuid, text) to authenticated;
