-- Script to generate 10 test bills
begin;

-- Run as "service_role" for this SQL session
select set_config('request.jwt.claim.role', 'service_role', true);

do $$
declare
  v_patient_id uuid;
  v_bill_id uuid;
  v_consultation_id uuid;
  i int;
begin
  select u.id into v_patient_id
  from auth.users u
  where lower(u.email) = lower('devansh.singh20045@gmail.com')
  limit 1;

  if v_patient_id is null then
    raise exception 'Search failed: no auth.users row for email devansh.singh20045@gmail.com';
  end if;

  for i in 1..10 loop
    v_consultation_id := gen_random_uuid();
    
    -- Create consultation bill
    select (public.create_consultation_bill(
      v_consultation_id,
      v_patient_id,
      (40 + (random() * 60))::numeric(12,2), -- random fee between 40 and 100
      'Test Consultation #' || i
    )).id into v_bill_id;

    -- Add a medicine item
    perform public.add_bill_item(
      v_bill_id,
      'medicine',
      gen_random_uuid(),
      'Test Medicine ' || i,
      1,
      (10 + (random() * 20))::numeric(12,2)
    );

    -- Add a lab test item
    perform public.add_bill_item(
      v_bill_id,
      'lab_test',
      gen_random_uuid(),
      'Test Lab Exam ' || i,
      1,
      (20 + (random() * 30))::numeric(12,2)
    );
  end loop;

  raise notice 'Successfully generated 10 test bills for patient %', v_patient_id;
end
$$;

commit;
