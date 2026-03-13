-- Add availability for a specific doctor on March 14, 2026 (Asia/Kolkata).
-- Kept idempotent so re-running migrations is safe.

insert into public.doctor_availability (
  doctor_id,
  start_time,
  end_time,
  status,
  notes
)
select
  'b81b81f3-d571-448f-b488-4722195116f4'::uuid,
  '2026-03-14 09:00:00+05:30'::timestamptz,
  '2026-03-14 12:00:00+05:30'::timestamptz,
  'available'::public.availability_status,
  'Seeded by migration for patient booking slots'
where not exists (
  select 1
  from public.doctor_availability da
  where da.doctor_id = 'b81b81f3-d571-448f-b488-4722195116f4'::uuid
    and da.start_time = '2026-03-14 09:00:00+05:30'::timestamptz
    and da.end_time = '2026-03-14 12:00:00+05:30'::timestamptz
    and da.status = 'available'::public.availability_status
);

insert into public.doctor_availability (
  doctor_id,
  start_time,
  end_time,
  status,
  notes
)
select
  'b81b81f3-d571-448f-b488-4722195116f4'::uuid,
  '2026-03-14 14:00:00+05:30'::timestamptz,
  '2026-03-14 17:00:00+05:30'::timestamptz,
  'available'::public.availability_status,
  'Seeded by migration for patient booking slots'
where not exists (
  select 1
  from public.doctor_availability da
  where da.doctor_id = 'b81b81f3-d571-448f-b488-4722195116f4'::uuid
    and da.start_time = '2026-03-14 14:00:00+05:30'::timestamptz
    and da.end_time = '2026-03-14 17:00:00+05:30'::timestamptz
    and da.status = 'available'::public.availability_status
);
