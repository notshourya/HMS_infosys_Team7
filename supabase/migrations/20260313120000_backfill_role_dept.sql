-- Backfill doctor_accounts.department_id from staff_accounts for existing doctors
-- that were provisioned before the role/entity refactor migration.
-- Also backfill nurse_accounts, lab_accounts, pharmacy_accounts for completeness.

begin;

-- Doctors
update public.doctor_accounts da
   set department_id = sa.department_id,
       updated_at    = now()
  from public.staff_accounts sa
 where sa.user_id = da.user_id
   and da.department_id is null
   and sa.department_id is not null;

-- Nurses
update public.nurse_accounts na
   set department_id = sa.department_id,
       updated_at    = now()
  from public.staff_accounts sa
 where sa.user_id = na.user_id
   and na.department_id is null
   and sa.department_id is not null;

-- Lab staff
update public.lab_accounts la
   set department_id = sa.department_id,
       updated_at    = now()
  from public.staff_accounts sa
 where sa.user_id = la.user_id
   and la.department_id is null
   and sa.department_id is not null;

-- Pharmacy staff
update public.pharmacy_accounts pa
   set department_id = sa.department_id,
       updated_at    = now()
  from public.staff_accounts sa
 where sa.user_id = pa.user_id
   and pa.department_id is null
   and sa.department_id is not null;

commit;
