-- Seed: mock billing data for a specific patient (via RPC only)
-- Safe/idempotent: re-running won't create duplicate bills/items for the same fixed consultation_id.

begin;

-- Run as "service_role" for this SQL session (matches our RPC guards).
select set_config('request.jwt.claim.role', 'service_role', true);

do $$
declare
  v_patient_id uuid;
  v_bill_id uuid;
  v_consultation_id uuid := '8c3f4a3e-0fd2-4bf8-9f1a-3f1b54f63e2a'; -- fixed for idempotent seeding
begin
  select u.id into v_patient_id
  from auth.users u
  where lower(u.email) = lower('devansh.singh20045@gmail.com')
  limit 1;

  if v_patient_id is null then
    raise exception 'Seed failed: no auth.users row for email devansh.singh20045@gmail.com';
  end if;

  -- Create (or reuse) an open bill for the fixed consultation_id.
  select (public.create_consultation_bill(
    v_consultation_id,
    v_patient_id,
    49.99,
    'Consultation fee'
  )).id
  into v_bill_id;

  -- Add a medicine line item (guarded for idempotency).
  if not exists (
    select 1 from public.bill_items bi
    where bi.bill_id = v_bill_id
      and bi.item_type = 'medicine'
      and bi.description = 'Amoxicillin 500mg'
      and bi.status = 'active'
  ) then
    perform public.add_bill_item(
      v_bill_id,
      'medicine',
      '3a03d12e-5f0f-4c3c-9c66-7f3a4b8fd5a1',
      'Amoxicillin 500mg',
      2,
      12.50
    );
  end if;

  -- Add a lab test line item (guarded for idempotency).
  if not exists (
    select 1 from public.bill_items bi
    where bi.bill_id = v_bill_id
      and bi.item_type = 'lab_test'
      and bi.description = 'Complete Blood Count (CBC)'
      and bi.status = 'active'
  ) then
    perform public.add_bill_item(
      v_bill_id,
      'lab_test',
      'f9a5d1d4-8d8c-4c6a-9c13-7b6fd2b6c2a9',
      'Complete Blood Count (CBC)',
      1,
      30.00
    );
  end if;

  raise notice 'Seeded bill_id=% for patient_id=% (consultation_id=%)', v_bill_id, v_patient_id, v_consultation_id;
end
$$;

commit;

