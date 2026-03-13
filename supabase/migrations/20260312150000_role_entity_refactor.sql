-- HMS role/entity refactor
-- Keep profiles as thin identity layer and move role/domain detail into dedicated tables.

begin;

-- 0) Ensure employee-code prerequisites exist
alter table public.staff_accounts
    add column if not exists employee_code text;

update public.staff_accounts
   set employee_code = 'EMP_' || substring(replace(user_id::text, '-', '') for 8)
 where employee_code is null;

alter table public.staff_accounts
    alter column employee_code set not null;

create unique index if not exists staff_accounts_employee_code_lower_key
    on public.staff_accounts (lower(employee_code));

alter table public.staff_invites
    add column if not exists employee_code text;

create index if not exists staff_invites_employee_code_idx
    on public.staff_invites (lower(employee_code));

-- 1) Role assignment table (source of truth for roles)
create table if not exists public.user_role_assignments (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.profiles(id) on delete cascade,
    role public.app_role not null,
    is_primary boolean not null default false,
    is_active boolean not null default true,
    assigned_by uuid references public.profiles(id),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    constraint user_role_assignments_user_role_key unique (user_id, role)
);

create index if not exists idx_user_role_assignments_user_id
    on public.user_role_assignments(user_id);

create index if not exists idx_user_role_assignments_role
    on public.user_role_assignments(role);

create unique index if not exists idx_user_role_assignments_primary_active
    on public.user_role_assignments(user_id)
    where (is_primary and is_active);

-- 2) Role-specific entity tables
create table if not exists public.doctor_accounts (
    user_id uuid primary key references public.profiles(id) on delete cascade,
    department_id uuid references public.departments(id) on delete set null,
    designation text,
    license_no text,
    specialization text,
    is_department_head boolean not null default false,
    weekly_min_hours integer not null default 40 check (weekly_min_hours between 1 and 120),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create table if not exists public.nurse_accounts (
    user_id uuid primary key references public.profiles(id) on delete cascade,
    department_id uuid references public.departments(id) on delete set null,
    designation text,
    license_no text,
    weekly_min_hours integer not null default 40 check (weekly_min_hours between 1 and 120),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create table if not exists public.lab_accounts (
    user_id uuid primary key references public.profiles(id) on delete cascade,
    department_id uuid references public.departments(id) on delete set null,
    designation text,
    license_no text,
    weekly_min_hours integer not null default 40 check (weekly_min_hours between 1 and 120),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create table if not exists public.pharmacy_accounts (
    user_id uuid primary key references public.profiles(id) on delete cascade,
    department_id uuid references public.departments(id) on delete set null,
    designation text,
    license_no text,
    weekly_min_hours integer not null default 40 check (weekly_min_hours between 1 and 120),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create table if not exists public.admin_accounts (
    user_id uuid primary key references public.profiles(id) on delete cascade,
    department_id uuid references public.departments(id) on delete set null,
    designation text,
    weekly_min_hours integer not null default 40 check (weekly_min_hours between 1 and 120),
    can_override_schedule boolean not null default true,
    sla_approve_hours integer not null default 24 check (sla_approve_hours between 1 and 168),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

-- 3) Updated-at trigger helper
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
    new.updated_at = now();
    return new;
end;
$$;

drop trigger if exists trg_user_role_assignments_updated_at on public.user_role_assignments;
create trigger trg_user_role_assignments_updated_at
before update on public.user_role_assignments
for each row execute function public.set_updated_at();

drop trigger if exists trg_doctor_accounts_updated_at on public.doctor_accounts;
create trigger trg_doctor_accounts_updated_at
before update on public.doctor_accounts
for each row execute function public.set_updated_at();

drop trigger if exists trg_nurse_accounts_updated_at on public.nurse_accounts;
create trigger trg_nurse_accounts_updated_at
before update on public.nurse_accounts
for each row execute function public.set_updated_at();

drop trigger if exists trg_lab_accounts_updated_at on public.lab_accounts;
create trigger trg_lab_accounts_updated_at
before update on public.lab_accounts
for each row execute function public.set_updated_at();

drop trigger if exists trg_pharmacy_accounts_updated_at on public.pharmacy_accounts;
create trigger trg_pharmacy_accounts_updated_at
before update on public.pharmacy_accounts
for each row execute function public.set_updated_at();

drop trigger if exists trg_admin_accounts_updated_at on public.admin_accounts;
create trigger trg_admin_accounts_updated_at
before update on public.admin_accounts
for each row execute function public.set_updated_at();

-- 4) Backfill role assignments from legacy profiles.role
insert into public.user_role_assignments (
    user_id,
    role,
    is_primary,
    is_active,
    assigned_by
)
select
    p.id,
    p.role,
    true,
    coalesce(p.is_active, true),
    p.id
from public.profiles p
where p.role is not null
on conflict (user_id, role)
do update set
    is_primary = excluded.is_primary,
    is_active = excluded.is_active,
    updated_at = now();

-- 5) Backfill role-specific tables from staff_accounts + role assignments
insert into public.doctor_accounts (
    user_id,
    department_id,
    designation,
    license_no,
    specialization,
    is_department_head,
    weekly_min_hours
)
select
    r.user_id,
    s.department_id,
    s.designation,
    s.license_no,
    coalesce(s.designation, 'Doctor'),
    false,
    40
from public.user_role_assignments r
left join public.staff_accounts s on s.user_id = r.user_id
where r.role = 'doctor'::public.app_role
  and r.is_active
on conflict (user_id)
do update set
    department_id = excluded.department_id,
    designation = excluded.designation,
    license_no = excluded.license_no,
    specialization = excluded.specialization,
    updated_at = now();

insert into public.nurse_accounts (
    user_id,
    department_id,
    designation,
    license_no,
    weekly_min_hours
)
select
    r.user_id,
    s.department_id,
    s.designation,
    s.license_no,
    40
from public.user_role_assignments r
left join public.staff_accounts s on s.user_id = r.user_id
where r.role = 'nurse'::public.app_role
  and r.is_active
on conflict (user_id)
do update set
    department_id = excluded.department_id,
    designation = excluded.designation,
    license_no = excluded.license_no,
    updated_at = now();

insert into public.lab_accounts (
    user_id,
    department_id,
    designation,
    license_no,
    weekly_min_hours
)
select
    r.user_id,
    s.department_id,
    s.designation,
    s.license_no,
    40
from public.user_role_assignments r
left join public.staff_accounts s on s.user_id = r.user_id
where r.role = 'lab_staff'::public.app_role
  and r.is_active
on conflict (user_id)
do update set
    department_id = excluded.department_id,
    designation = excluded.designation,
    license_no = excluded.license_no,
    updated_at = now();

insert into public.pharmacy_accounts (
    user_id,
    department_id,
    designation,
    license_no,
    weekly_min_hours
)
select
    r.user_id,
    s.department_id,
    s.designation,
    s.license_no,
    40
from public.user_role_assignments r
left join public.staff_accounts s on s.user_id = r.user_id
where r.role = 'pharmacy_staff'::public.app_role
  and r.is_active
on conflict (user_id)
do update set
    department_id = excluded.department_id,
    designation = excluded.designation,
    license_no = excluded.license_no,
    updated_at = now();

insert into public.admin_accounts (
    user_id,
    department_id,
    designation,
    weekly_min_hours,
    can_override_schedule,
    sla_approve_hours
)
select
    r.user_id,
    s.department_id,
    coalesce(s.designation, 'Administrator'),
    40,
    true,
    24
from public.user_role_assignments r
left join public.staff_accounts s on s.user_id = r.user_id
where r.role = 'admin'::public.app_role
  and r.is_active
on conflict (user_id)
do update set
    department_id = excluded.department_id,
    designation = excluded.designation,
    can_override_schedule = excluded.can_override_schedule,
    sla_approve_hours = excluded.sla_approve_hours,
    updated_at = now();

-- 6) Keep profiles.role synced for backward compatibility
create or replace function public.refresh_profile_primary_role(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    v_role public.app_role;
begin
    select ura.role
      into v_role
      from public.user_role_assignments ura
     where ura.user_id = p_user_id
       and ura.is_active
     order by ura.is_primary desc, ura.updated_at desc, ura.created_at desc
     limit 1;

    update public.profiles p
       set role = v_role,
           updated_at = now()
     where p.id = p_user_id;
end;
$$;

create or replace function public.trg_sync_profile_role_from_assignments()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    perform public.refresh_profile_primary_role(coalesce(new.user_id, old.user_id));
    return null;
end;
$$;

drop trigger if exists trg_user_role_assignments_profile_role_sync on public.user_role_assignments;
create trigger trg_user_role_assignments_profile_role_sync
after insert or update or delete on public.user_role_assignments
for each row execute function public.trg_sync_profile_role_from_assignments();

-- One-time sync for existing rows
update public.profiles p
   set role = ranked.role,
       updated_at = now()
  from (
    select distinct on (ura.user_id)
           ura.user_id,
           ura.role
      from public.user_role_assignments ura
     where ura.is_active
     order by ura.user_id, ura.is_primary desc, ura.updated_at desc, ura.created_at desc
  ) ranked
 where p.id = ranked.user_id
   and p.role is distinct from ranked.role;

-- 7) Re-define is_admin() against role assignments
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
    select exists (
        select 1
          from public.user_role_assignments ura
         where ura.user_id = auth.uid()
           and ura.role = 'admin'::public.app_role
           and ura.is_active
    );
$$;

grant execute on function public.is_admin() to anon, authenticated, service_role;

-- 8) RLS for new tables
alter table public.user_role_assignments enable row level security;
alter table public.doctor_accounts enable row level security;
alter table public.nurse_accounts enable row level security;
alter table public.lab_accounts enable row level security;
alter table public.pharmacy_accounts enable row level security;
alter table public.admin_accounts enable row level security;

-- user_role_assignments policies
drop policy if exists user_role_assignments_select_self_or_admin on public.user_role_assignments;
create policy user_role_assignments_select_self_or_admin
on public.user_role_assignments
for select
to authenticated
using (
    user_id = auth.uid() or public.is_admin()
);

drop policy if exists user_role_assignments_admin_insert on public.user_role_assignments;
create policy user_role_assignments_admin_insert
on public.user_role_assignments
for insert
to authenticated
with check (public.is_admin());

drop policy if exists user_role_assignments_admin_update on public.user_role_assignments;
create policy user_role_assignments_admin_update
on public.user_role_assignments
for update
to authenticated
using (public.is_admin())
with check (public.is_admin());

drop policy if exists user_role_assignments_admin_delete on public.user_role_assignments;
create policy user_role_assignments_admin_delete
on public.user_role_assignments
for delete
to authenticated
using (public.is_admin());

-- doctor_accounts policies
drop policy if exists doctor_accounts_select on public.doctor_accounts;
create policy doctor_accounts_select
on public.doctor_accounts
for select
to authenticated
using (
    user_id = auth.uid()
    or public.is_admin()
    or exists (
        select 1
          from public.user_role_assignments ura
         where ura.user_id = doctor_accounts.user_id
           and ura.role = 'doctor'::public.app_role
           and ura.is_active
    )
);

drop policy if exists doctor_accounts_admin_insert on public.doctor_accounts;
create policy doctor_accounts_admin_insert
on public.doctor_accounts
for insert
to authenticated
with check (public.is_admin());

drop policy if exists doctor_accounts_admin_update on public.doctor_accounts;
create policy doctor_accounts_admin_update
on public.doctor_accounts
for update
to authenticated
using (public.is_admin())
with check (public.is_admin());

drop policy if exists doctor_accounts_admin_delete on public.doctor_accounts;
create policy doctor_accounts_admin_delete
on public.doctor_accounts
for delete
to authenticated
using (public.is_admin());

-- nurse_accounts policies
drop policy if exists nurse_accounts_select_self_or_admin on public.nurse_accounts;
create policy nurse_accounts_select_self_or_admin
on public.nurse_accounts
for select
to authenticated
using (user_id = auth.uid() or public.is_admin());

drop policy if exists nurse_accounts_admin_insert on public.nurse_accounts;
create policy nurse_accounts_admin_insert
on public.nurse_accounts
for insert
to authenticated
with check (public.is_admin());

drop policy if exists nurse_accounts_admin_update on public.nurse_accounts;
create policy nurse_accounts_admin_update
on public.nurse_accounts
for update
to authenticated
using (public.is_admin())
with check (public.is_admin());

drop policy if exists nurse_accounts_admin_delete on public.nurse_accounts;
create policy nurse_accounts_admin_delete
on public.nurse_accounts
for delete
to authenticated
using (public.is_admin());

-- lab_accounts policies
drop policy if exists lab_accounts_select_self_or_admin on public.lab_accounts;
create policy lab_accounts_select_self_or_admin
on public.lab_accounts
for select
to authenticated
using (user_id = auth.uid() or public.is_admin());

drop policy if exists lab_accounts_admin_insert on public.lab_accounts;
create policy lab_accounts_admin_insert
on public.lab_accounts
for insert
to authenticated
with check (public.is_admin());

drop policy if exists lab_accounts_admin_update on public.lab_accounts;
create policy lab_accounts_admin_update
on public.lab_accounts
for update
to authenticated
using (public.is_admin())
with check (public.is_admin());

drop policy if exists lab_accounts_admin_delete on public.lab_accounts;
create policy lab_accounts_admin_delete
on public.lab_accounts
for delete
to authenticated
using (public.is_admin());

-- pharmacy_accounts policies
drop policy if exists pharmacy_accounts_select_self_or_admin on public.pharmacy_accounts;
create policy pharmacy_accounts_select_self_or_admin
on public.pharmacy_accounts
for select
to authenticated
using (user_id = auth.uid() or public.is_admin());

drop policy if exists pharmacy_accounts_admin_insert on public.pharmacy_accounts;
create policy pharmacy_accounts_admin_insert
on public.pharmacy_accounts
for insert
to authenticated
with check (public.is_admin());

drop policy if exists pharmacy_accounts_admin_update on public.pharmacy_accounts;
create policy pharmacy_accounts_admin_update
on public.pharmacy_accounts
for update
to authenticated
using (public.is_admin())
with check (public.is_admin());

drop policy if exists pharmacy_accounts_admin_delete on public.pharmacy_accounts;
create policy pharmacy_accounts_admin_delete
on public.pharmacy_accounts
for delete
to authenticated
using (public.is_admin());

-- admin_accounts policies
drop policy if exists admin_accounts_select_self_or_admin on public.admin_accounts;
create policy admin_accounts_select_self_or_admin
on public.admin_accounts
for select
to authenticated
using (user_id = auth.uid() or public.is_admin());

drop policy if exists admin_accounts_admin_insert on public.admin_accounts;
create policy admin_accounts_admin_insert
on public.admin_accounts
for insert
to authenticated
with check (public.is_admin());

drop policy if exists admin_accounts_admin_update on public.admin_accounts;
create policy admin_accounts_admin_update
on public.admin_accounts
for update
to authenticated
using (public.is_admin())
with check (public.is_admin());

drop policy if exists admin_accounts_admin_delete on public.admin_accounts;
create policy admin_accounts_admin_delete
on public.admin_accounts
for delete
to authenticated
using (public.is_admin());

commit;
