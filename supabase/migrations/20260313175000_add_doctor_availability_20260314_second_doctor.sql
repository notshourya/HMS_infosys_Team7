-- Add availability for a second doctor on March 14, 2026 (Asia/Kolkata).
-- Kept idempotent so re-running migrations is safe.

insert into public.doctor_availability (
  doctor_id,
  start_time,
  end_time,
  status,
  notes
)
select
  '90e831bf-319c-4a21-addd-fdfca5266ccf'::uuid,
  '2026-03-14 09:00:00+05:30'::timestamptz,
  '2026-03-14 12:00:00+05:30'::timestamptz,
  'available'::public.availability_status,
  'Seeded by migration for patient booking slots'
where not exists (
  select 1
  from public.doctor_availability da
  where da.doctor_id = '90e831bf-319c-4a21-addd-fdfca5266ccf'::uuid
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
  '90e831bf-319c-4a21-addd-fdfca5266ccf'::uuid,
  '2026-03-14 14:00:00+05:30'::timestamptz,
  '2026-03-14 17:00:00+05:30'::timestamptz,
  'available'::public.availability_status,
  'Seeded by migration for patient booking slots'
where not exists (
  select 1
  from public.doctor_availability da
  where da.doctor_id = '90e831bf-319c-4a21-addd-fdfca5266ccf'::uuid
    and da.start_time = '2026-03-14 14:00:00+05:30'::timestamptz
    and da.end_time = '2026-03-14 17:00:00+05:30'::timestamptz
    and da.status = 'available'::public.availability_status
);
