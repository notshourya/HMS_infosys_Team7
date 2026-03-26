begin;

-- ============================================================================
-- create_appointment_bill(p_appointment_id, p_patient_id)
--
-- Creates a bill + ₹200 consultation line item for an appointment booking.
-- Intended to be called by the patient's iOS client (authenticated role).
--
-- Idempotent: if an open bill already exists for this appointment
-- it returns that bill's id rather than creating a duplicate.
-- ============================================================================

create or replace function public.create_appointment_bill(
    p_appointment_id uuid,
    p_patient_id     uuid
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
    v_bill_id uuid;
begin
    -- Reuse existing open bill if one already exists for this appointment.
    select id into v_bill_id
    from public.bills
    where consultation_id = p_appointment_id
      and status          = 'open'
    limit 1;

    if v_bill_id is null then
        insert into public.bills (consultation_id, patient_id, status)
        values (p_appointment_id, p_patient_id, 'open')
        returning id into v_bill_id;
    end if;

    -- Ensure exactly one active consultation item exists on the bill.
    if not exists (
        select 1
        from public.bill_items
        where bill_id   = v_bill_id
          and item_type = 'consultation'
          and status    = 'active'
    ) then
        insert into public.bill_items (
            bill_id,
            item_type,
            reference_id,
            description,
            quantity,
            unit_price,
            total_price,
            status
        ) values (
            v_bill_id,
            'consultation',
            p_appointment_id,
            'Consultation Fee',
            1,
            200.00,
            200.00,
            'active'
        );
    end if;

    return v_bill_id;
end;
$$;

-- Grant to authenticated so the iOS patient client can call it directly
-- using the patient's JWT (no service_role key required in-app).
revoke all on function public.create_appointment_bill(uuid, uuid) from public;
grant execute on function public.create_appointment_bill(uuid, uuid) to authenticated;

commit;
