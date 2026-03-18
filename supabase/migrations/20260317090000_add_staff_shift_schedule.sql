-- Ensure staff shift schedules can be stored by admin UI.
alter table public.staff_accounts
  add column if not exists shift_schedule jsonb;

