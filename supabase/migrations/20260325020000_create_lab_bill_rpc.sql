begin;

-- ============================================================================
-- create_lab_bill(p_lab_test_id, p_patient_id)
--
-- Creates one bill + one bill_item (Lab Test Fee, ₹300) for a lab test booking.
-- Called by the patient iOS client (authenticated role).
-- Returns the new bill_id.
-- ============================================================================

create or replace function public.create_lab_bill(
    p_lab_test_id uuid,
    p_patient_id  uuid
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
    v_bill_id uuid;
begin
    -- Create the bill (consultation_id stores the lab_test_id reference)
    insert into public.bills (consultation_id, patient_id, status)
    values (p_lab_test_id, p_patient_id, 'open')
    returning id into v_bill_id;

    -- Single line item for the lab test fee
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
        'lab_test',
        p_lab_test_id,
        'Lab Test Fee',
        1,
        300.00,
        300.00,
        'active'
    );

    return v_bill_id;
end;
$$;

-- Grant to authenticated so the iOS patient client can call it directly.
revoke all on function public.create_lab_bill(uuid, uuid) from public;
grant execute on function public.create_lab_bill(uuid, uuid) to authenticated;

commit;
