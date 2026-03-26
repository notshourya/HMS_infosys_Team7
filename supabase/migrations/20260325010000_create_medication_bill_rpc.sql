begin;

-- ============================================================================
-- create_medication_bill(p_prescription_id, p_patient_id, p_items)
--
-- Creates one bill + N medicine line items for a medication purchase.
-- Called by the patient iOS client (authenticated role).
-- Returns the new bill_id.
-- ============================================================================

create or replace function public.create_medication_bill(
    p_prescription_id uuid,
    p_patient_id      uuid,
    p_items           jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
    v_bill_id   uuid;
    v_item      jsonb;
    v_ref_id    uuid;
    v_desc      text;
    v_qty       integer;
    v_unit_price numeric(12,2);
begin
    -- Validate items array is non-empty
    if jsonb_array_length(p_items) = 0 then
        raise exception 'p_items must contain at least one item';
    end if;

    -- Create the bill
    insert into public.bills (consultation_id, patient_id, status)
    values (p_prescription_id, p_patient_id, 'open')
    returning id into v_bill_id;

    -- Insert one bill_items row per item in the JSONB array
    for v_item in select * from jsonb_array_elements(p_items)
    loop
        v_ref_id     := (v_item ->> 'reference_id')::uuid;
        v_desc       := v_item ->> 'description';
        v_qty        := (v_item ->> 'quantity')::integer;
        v_unit_price := (v_item ->> 'unit_price')::numeric(12,2);

        if v_qty is null or v_qty <= 0 then
            raise exception 'Invalid quantity in medication bill item';
        end if;
        if v_unit_price is null or v_unit_price < 0 then
            raise exception 'Invalid unit_price in medication bill item';
        end if;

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
            'medicine',
            v_ref_id,
            v_desc,
            v_qty,
            v_unit_price,
            (v_qty * v_unit_price)::numeric(12,2),
            'active'
        );
    end loop;

    return v_bill_id;
end;
$$;

-- Grant to authenticated so the iOS patient client can call it directly
-- using the patient's JWT (no service_role key required in-app).
revoke all on function public.create_medication_bill(uuid, uuid, jsonb) from public;
grant execute on function public.create_medication_bill(uuid, uuid, jsonb) to authenticated;

commit;
