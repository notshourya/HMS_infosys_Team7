-- Staff shift schedule: replaces shift_schedule JSONB column in staff_accounts
-- with a proper relational table for per-staff, per-date shift entries.

create table public.staff_shifts (
  id           uuid primary key default gen_random_uuid(),
  staff_id     uuid not null references public.profiles(id) on delete cascade,
  shift_date   date not null,
  start_time   time not null,
  end_time     time not null,
  notes        text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  constraint staff_shifts_time_check check (end_time > start_time)
);

create index on public.staff_shifts (staff_id, shift_date);

-- RLS
alter table public.staff_shifts enable row level security;

-- Admin can do anything
create policy "admin_all_staff_shifts" on public.staff_shifts
  for all using (
    exists (
      select 1 from public.profiles
      where id = auth.uid() and role = 'admin'
    )
  )
  with check (
    exists (
      select 1 from public.profiles
      where id = auth.uid() and role = 'admin'
    )
  );

-- Staff can read their own shifts
create policy "staff_read_own_shifts" on public.staff_shifts
  for select using (staff_id = auth.uid());
