-- ============================================================
-- HMS Appointment Slot System
-- Phase 1: Schema — weekly templates, concrete slots,
--           follow-up chain, in-app notifications,
--           rolling slot generation (pg_cron).
-- ============================================================

begin;

-- ── 0. Extend / reconcile appointment_status enum ───────────────────────────
-- The patient-booking migration used 'booked'; the Swift side uses a richer
-- set. We add every Swift-side value so both layers stay in sync.

do $$ begin
  -- Add values only when they don't already exist (9.6+ approach via pg_catalog)
  perform p.enumlabel
  from pg_catalog.pg_enum e
  join pg_catalog.pg_type t on t.oid = e.enumtypid
  join pg_catalog.pg_namespace n on n.oid = t.typnamespace
  cross join lateral (select e.enumlabel::text as enumlabel) p
  where n.nspname = 'public' and t.typname = 'appointment_status';
exception when others then null;
end $$;

-- Each ALTER TYPE … ADD VALUE must run outside a transaction to be safe on
-- Supabase's Postgres. We wrap each in its own DO so one failure doesn't
-- abort the rest.
do $$ begin alter type public.appointment_status add value if not exists 'pending';    exception when others then null; end $$;
do $$ begin alter type public.appointment_status add value if not exists 'confirmed';  exception when others then null; end $$;
do $$ begin alter type public.appointment_status add value if not exists 'declined';   exception when others then null; end $$;
do $$ begin alter type public.appointment_status add value if not exists 'in_progress'; exception when others then null; end $$;
do $$ begin alter type public.appointment_status add value if not exists 'completed';  exception when others then null; end $$;
do $$ begin alter type public.appointment_status add value if not exists 'follow_up_pending'; exception when others then null; end $$;
do $$ begin alter type public.appointment_status add value if not exists 'cancelled';  exception when others then null; end $$;
do $$ begin alter type public.appointment_status add value if not exists 'rescheduled'; exception when others then null; end $$;

-- ── 1. New enum types ────────────────────────────────────────────────────────

do $$ begin
  create type public.template_status as enum ('pending','approved','modified','rejected');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.slot_status as enum ('available','booked','blocked','completed');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.notification_type as enum (
    'appointment_booked',
    'appointment_rescheduled',
    'appointment_cancelled',
    'follow_up_marked',
    'slot_request_reviewed',
    'slot_auto_cancelled'
  );
exception when duplicate_object then null; end $$;

-- ── 2. doctor_weekly_templates ───────────────────────────────────────────────
-- Stores the doctor's proposed recurring weekly slot pattern.
-- slot_rules: [{day_of_week: 1, start_time: "09:00", end_time: "10:30"}, ...]
-- day_of_week: 0=Sun … 6=Sat

create table if not exists public.doctor_weekly_templates (
  id                 uuid primary key default gen_random_uuid(),
  doctor_id          uuid not null references public.profiles(id) on delete cascade,
  slot_rules         jsonb not null default '[]'::jsonb,
  total_weekly_hours numeric(5,2) not null default 0
    check (total_weekly_hours >= 0),
  status             public.template_status not null default 'pending',
  admin_notes        text,
  reviewed_by        uuid references public.profiles(id) on delete set null,
  reviewed_at        timestamptz,
  effective_from     date,            -- first Monday this template applies
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);

create index if not exists idx_dwt_doctor_id
  on public.doctor_weekly_templates(doctor_id);
create index if not exists idx_dwt_status
  on public.doctor_weekly_templates(status);

-- ── 3. doctor_slots ─────────────────────────────────────────────────────────
-- Concrete, date-specific slots generated from an approved template
-- (template_id set) or added manually as one-off exceptions (template_id null).
-- No circular FK back to appointments — linkage is via appointments.slot_id.

create table if not exists public.doctor_slots (
  id             uuid primary key default gen_random_uuid(),
  doctor_id      uuid not null references public.profiles(id) on delete cascade,
  template_id    uuid references public.doctor_weekly_templates(id) on delete set null,
  slot_date      date not null,
  start_time     time not null,
  end_time       time not null,
  status         public.slot_status not null default 'available',
  blocked_reason text,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),

  constraint doctor_slots_valid_window check (end_time > start_time)
);

create index if not exists idx_ds_doctor_date
  on public.doctor_slots(doctor_id, slot_date);
create index if not exists idx_ds_status
  on public.doctor_slots(status);

-- Prevent a doctor from having two overlapping slots on the same date.
-- Uses tsrange (plain timestamp, immutable) so it can be used in an exclusion index.
create extension if not exists btree_gist;
do $$ begin
  alter table public.doctor_slots
    add constraint doctor_slots_no_overlap
    exclude using gist (
      doctor_id with =,
      tsrange(
        (slot_date + start_time)::timestamp,
        (slot_date + end_time)::timestamp,
        '[)'
      ) with &&
    )
    where (status <> 'blocked');
exception when duplicate_object then null; end $$;

-- ── 4. Extend appointments ───────────────────────────────────────────────────
-- slot_id       → which concrete slot was booked (null for legacy / follow-up pending)
-- is_follow_up  → true when this appointment was triggered by a follow-up request
-- parent_appointment_id → FK to the original appointment that generated the follow-up

alter table public.appointments
  add column if not exists slot_id               uuid references public.doctor_slots(id) on delete set null,
  add column if not exists is_follow_up          boolean not null default false,
  add column if not exists parent_appointment_id uuid references public.appointments(id) on delete set null;

create index if not exists idx_appt_slot_id
  on public.appointments(slot_id) where slot_id is not null;
create index if not exists idx_appt_parent
  on public.appointments(parent_appointment_id) where parent_appointment_id is not null;

-- ── 5. in_app_notifications ──────────────────────────────────────────────────

create table if not exists public.in_app_notifications (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles(id) on delete cascade,
  type       public.notification_type not null,
  title      text not null,
  body       text not null,
  payload    jsonb not null default '{}'::jsonb,  -- {appointment_id, slot_id, …}
  is_read    boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists idx_notif_user_unread
  on public.in_app_notifications(user_id, created_at desc)
  where not is_read;

-- ── 6. RLS ───────────────────────────────────────────────────────────────────

alter table public.doctor_weekly_templates enable row level security;
alter table public.doctor_slots             enable row level security;
alter table public.in_app_notifications     enable row level security;

-- doctor_weekly_templates
drop policy if exists dwt_select_own_or_admin  on public.doctor_weekly_templates;
drop policy if exists dwt_insert_own           on public.doctor_weekly_templates;
drop policy if exists dwt_update_own_or_admin  on public.doctor_weekly_templates;

create policy dwt_select_own_or_admin on public.doctor_weekly_templates
  for select using (
    doctor_id = auth.uid()
    or exists (
      select 1 from public.user_role_assignments ura
      where ura.user_id = auth.uid() and ura.role = 'admin' and ura.is_active
    )
  );

create policy dwt_insert_own on public.doctor_weekly_templates
  for insert with check (doctor_id = auth.uid());

create policy dwt_update_own_or_admin on public.doctor_weekly_templates
  for update using (
    doctor_id = auth.uid()
    or exists (
      select 1 from public.user_role_assignments ura
      where ura.user_id = auth.uid() and ura.role = 'admin' and ura.is_active
    )
  );

-- doctor_slots: doctors manage own; authenticated users can read available slots
drop policy if exists ds_select_available      on public.doctor_slots;
drop policy if exists ds_select_own_doctor     on public.doctor_slots;
drop policy if exists ds_update_own_doctor     on public.doctor_slots;
drop policy if exists ds_insert_system         on public.doctor_slots;

create policy ds_select_available on public.doctor_slots
  for select using (
    auth.uid() is not null
    and (
      status = 'available'
      or doctor_id = auth.uid()
      or exists (
        select 1 from public.user_role_assignments ura
        where ura.user_id = auth.uid() and ura.role = 'admin' and ura.is_active
      )
    )
  );

create policy ds_update_own_doctor on public.doctor_slots
  for update using (doctor_id = auth.uid());

create policy ds_insert_system on public.doctor_slots
  for insert with check (
    doctor_id = auth.uid()
    or exists (
      select 1 from public.user_role_assignments ura
      where ura.user_id = auth.uid() and ura.role = 'admin' and ura.is_active
    )
  );

-- in_app_notifications: each user sees only their own
drop policy if exists notif_select_own  on public.in_app_notifications;
drop policy if exists notif_update_own  on public.in_app_notifications;

create policy notif_select_own on public.in_app_notifications
  for select using (user_id = auth.uid());

create policy notif_update_own on public.in_app_notifications
  for update using (user_id = auth.uid());

-- ── 7. Slot generation helper ─────────────────────────────────────────────────
-- Called when admin approves a template, and weekly by pg_cron.
-- Generates slots for the next 8 calendar weeks from `from_date` (defaults today).

create or replace function public.generate_slots_for_template(
  p_template_id uuid,
  p_from_date   date default current_date,
  p_weeks       int  default 8
)
returns int   -- number of slots created
language plpgsql
security definer
set search_path = public
as $$
declare
  v_template    public.doctor_weekly_templates;
  v_rule        jsonb;
  v_week_start  date;
  v_slot_date   date;
  v_start_time  time;
  v_end_time    time;
  v_created     int := 0;
  v_horizon     date;
begin
  select * into v_template
  from public.doctor_weekly_templates
  where id = p_template_id and status = 'approved';

  if not found then
    raise exception 'template_not_found_or_not_approved';
  end if;

  -- Always begin on the Monday of the current week or effective_from, whichever is later
  v_week_start := greatest(
    p_from_date - (extract(isodow from p_from_date)::int - 1),
    coalesce(v_template.effective_from, p_from_date)
  );
  v_horizon := v_week_start + (p_weeks * 7);

  for v_rule in select * from jsonb_array_elements(v_template.slot_rules)
  loop
    v_start_time := (v_rule->>'start_time')::time;
    v_end_time   := (v_rule->>'end_time')::time;

    -- day_of_week: 1=Mon … 7=Sun (ISO)
    -- slot_date for a given week: week_start + (day_of_week - 1)
    declare
      v_dow int := (v_rule->>'day_of_week')::int;  -- 1..7
      v_cur date := v_week_start;
    begin
      while v_cur < v_horizon loop
        v_slot_date := v_cur + (v_dow - 1);

        -- Only future slots; skip if already exists for this template+date+time
        if v_slot_date >= p_from_date and not exists (
          select 1 from public.doctor_slots ds
          where ds.doctor_id   = v_template.doctor_id
            and ds.template_id = p_template_id
            and ds.slot_date   = v_slot_date
            and ds.start_time  = v_start_time
        ) then
          insert into public.doctor_slots
            (doctor_id, template_id, slot_date, start_time, end_time, status)
          values
            (v_template.doctor_id, p_template_id, v_slot_date, v_start_time, v_end_time, 'available');
          v_created := v_created + 1;
        end if;

        v_cur := v_cur + 7;   -- next week
      end loop;
    end;
  end loop;

  return v_created;
end;
$$;

-- ── 8. Rolling slot generator (run weekly via pg_cron) ───────────────────────
-- Generates slots for the 8th week ahead for every approved template,
-- so there's always an 8-week window available.

create or replace function public.roll_doctor_slots()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_template_id uuid;
  v_next_week   date;
begin
  -- Target: the Monday 8 weeks from now
  v_next_week := current_date
    - (extract(isodow from current_date)::int - 1)
    + 56;  -- +8 weeks

  for v_template_id in
    select id from public.doctor_weekly_templates where status = 'approved'
  loop
    perform public.generate_slots_for_template(v_template_id, v_next_week, 1);
  end loop;
end;
$$;

-- Schedule: every Sunday at midnight UTC
-- Only runs if pg_cron is enabled in Supabase project settings.
-- Enable via: Database → Extensions → pg_cron in the Supabase dashboard.
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    execute $cron$
      select cron.schedule(
        'roll-doctor-slots-weekly',
        '0 0 * * 0',
        'select public.roll_doctor_slots()'
      )
    $cron$;
  end if;
end $$;

-- ── 9. Atomic booking RPC (replaces the old book_appointment) ────────────────
-- Books a specific doctor_slot for the calling patient.
-- Enforces: slot must be available, patient role, 12-hr min not applicable on
-- fresh bookings (constraint is on reschedule/cancel).

create or replace function public.book_slot(
  p_slot_id  uuid,
  p_reason   text default null,
  p_notes    text default null
)
returns uuid  -- new appointment id
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient_id uuid := auth.uid();
  v_slot       public.doctor_slots;
  v_appt_id    uuid;
begin
  if v_patient_id is null then
    raise exception 'not_authenticated';
  end if;

  -- Lock the row to prevent double-booking
  select * into v_slot
  from public.doctor_slots
  where id = p_slot_id
  for update;

  if not found then
    raise exception 'slot_not_found';
  end if;

  if v_slot.status <> 'available' then
    raise exception 'slot_not_available';
  end if;

  -- Verify caller is a patient
  if not exists (
    select 1 from public.profiles
    where id = v_patient_id and role = 'patient'
  ) then
    raise exception 'only_patients_can_book';
  end if;

  -- Create appointment
  insert into public.appointments (
    patient_id, doctor_id, slot_id,
    starts_at, ends_at,
    status, reason, notes, created_by
  ) values (
    v_patient_id,
    v_slot.doctor_id,
    p_slot_id,
    (v_slot.slot_date + v_slot.start_time)::timestamptz,
    (v_slot.slot_date + v_slot.end_time)::timestamptz,
    'confirmed'::public.appointment_status,
    p_reason,
    p_notes,
    v_patient_id
  )
  returning id into v_appt_id;

  -- Freeze slot
  update public.doctor_slots
  set status = 'booked', updated_at = now()
  where id = p_slot_id;

  -- Notify doctor
  insert into public.in_app_notifications
    (user_id, type, title, body, payload)
  values (
    v_slot.doctor_id,
    'appointment_booked',
    'New Appointment Booked',
    'A patient has booked your slot on ' ||
      to_char(v_slot.slot_date, 'Mon DD') || ' at ' ||
      to_char(v_slot.start_time, 'HH12:MI AM'),
    jsonb_build_object('appointment_id', v_appt_id, 'slot_id', p_slot_id)
  );

  return v_appt_id;
end;
$$;

grant execute on function public.book_slot(uuid, text, text) to authenticated;

-- Drop old function signatures that conflict (return type changed)
drop function if exists public.cancel_appointment(uuid, text);
drop function if exists public.reschedule_appointment(uuid, uuid, text);

-- ── 10. Cancel appointment RPC ───────────────────────────────────────────────
-- Enforces 12-hour minimum notice. Frees the slot. Notifies the other party.

create or replace function public.cancel_appointment(
  p_appointment_id uuid,
  p_reason         text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_caller_id  uuid := auth.uid();
  v_appt       public.appointments;
  v_slot       public.doctor_slots;
  v_other_user uuid;
  v_notif_type public.notification_type;
begin
  select * into v_appt
  from public.appointments
  where id = p_appointment_id
  for update;

  if not found then
    raise exception 'appointment_not_found';
  end if;

  -- Only patient or the doctor on the appointment may cancel
  if v_appt.patient_id <> v_caller_id and v_appt.doctor_id <> v_caller_id then
    raise exception 'forbidden';
  end if;

  if v_appt.status not in (
    'confirmed'::public.appointment_status,
    'pending'::public.appointment_status
  ) then
    raise exception 'appointment_not_cancellable';
  end if;

  -- 12-hour notice check (skip for same-day admin/doctor cancellations)
  if v_appt.patient_id = v_caller_id
     and v_appt.starts_at - now() < interval '12 hours' then
    raise exception 'cancellation_too_late';
  end if;

  -- Update appointment
  update public.appointments
  set status     = 'cancelled'::public.appointment_status,
      notes      = coalesce(p_reason, notes),
      updated_at = now()
  where id = p_appointment_id;

  -- Free the slot
  if v_appt.slot_id is not null then
    update public.doctor_slots
    set status = 'available', updated_at = now()
    where id = v_appt.slot_id;
  end if;

  -- Notify the other party
  v_other_user  := case when v_caller_id = v_appt.patient_id
                     then v_appt.doctor_id
                     else v_appt.patient_id end;
  v_notif_type  := 'appointment_cancelled';

  insert into public.in_app_notifications
    (user_id, type, title, body, payload)
  values (
    v_other_user,
    v_notif_type,
    'Appointment Cancelled',
    'An appointment has been cancelled' ||
      coalesce(': ' || p_reason, '.'),
    jsonb_build_object('appointment_id', p_appointment_id)
  );
end;
$$;

grant execute on function public.cancel_appointment(uuid, text) to authenticated;

-- ── 11. Reschedule RPC ───────────────────────────────────────────────────────
-- Frees old slot, books new slot. 12-hour minimum on old slot.

create or replace function public.reschedule_appointment(
  p_appointment_id uuid,
  p_new_slot_id    uuid,
  p_reason         text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_caller_id uuid := auth.uid();
  v_appt      public.appointments;
  v_new_slot  public.doctor_slots;
begin
  select * into v_appt
  from public.appointments
  where id = p_appointment_id
  for update;

  if not found then raise exception 'appointment_not_found'; end if;

  if v_appt.patient_id <> v_caller_id and v_appt.doctor_id <> v_caller_id then
    raise exception 'forbidden';
  end if;

  if v_appt.status not in (
    'confirmed'::public.appointment_status,
    'pending'::public.appointment_status
  ) then
    raise exception 'appointment_not_reschedulable';
  end if;

  -- 12-hour notice
  if v_appt.starts_at - now() < interval '12 hours' then
    raise exception 'reschedule_too_late';
  end if;

  -- Lock new slot
  select * into v_new_slot
  from public.doctor_slots
  where id = p_new_slot_id
  for update;

  if not found then raise exception 'new_slot_not_found'; end if;
  if v_new_slot.status <> 'available' then raise exception 'new_slot_not_available'; end if;
  if v_new_slot.doctor_id <> v_appt.doctor_id then raise exception 'slot_doctor_mismatch'; end if;

  -- Free old slot
  if v_appt.slot_id is not null then
    update public.doctor_slots
    set status = 'available', updated_at = now()
    where id = v_appt.slot_id;
  end if;

  -- Book new slot
  update public.doctor_slots
  set status = 'booked', updated_at = now()
  where id = p_new_slot_id;

  -- Update appointment
  update public.appointments
  set slot_id    = p_new_slot_id,
      starts_at  = (v_new_slot.slot_date + v_new_slot.start_time)::timestamptz,
      ends_at    = (v_new_slot.slot_date + v_new_slot.end_time)::timestamptz,
      status     = 'rescheduled'::public.appointment_status,
      notes      = coalesce(p_reason, notes),
      updated_at = now()
  where id = p_appointment_id;

  -- Notify both parties
  insert into public.in_app_notifications (user_id, type, title, body, payload)
  values
    (v_appt.patient_id, 'appointment_rescheduled', 'Appointment Rescheduled',
     'Your appointment has been moved to ' ||
       to_char(v_new_slot.slot_date, 'Mon DD') || ' at ' ||
       to_char(v_new_slot.start_time, 'HH12:MI AM'),
     jsonb_build_object('appointment_id', p_appointment_id, 'slot_id', p_new_slot_id)),
    (v_appt.doctor_id, 'appointment_rescheduled', 'Appointment Rescheduled',
     'An appointment has been moved to ' ||
       to_char(v_new_slot.slot_date, 'Mon DD') || ' at ' ||
       to_char(v_new_slot.start_time, 'HH12:MI AM'),
     jsonb_build_object('appointment_id', p_appointment_id, 'slot_id', p_new_slot_id));
end;
$$;

grant execute on function public.reschedule_appointment(uuid, uuid, text) to authenticated;

-- ── 12. Doctor blocks a slot (may auto-cancel a booked appointment) ──────────

create or replace function public.block_doctor_slot(
  p_slot_id uuid,
  p_reason  text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_doctor_id uuid := auth.uid();
  v_slot      public.doctor_slots;
  v_appt      public.appointments;
begin
  select * into v_slot
  from public.doctor_slots
  where id = p_slot_id and doctor_id = v_doctor_id
  for update;

  if not found then raise exception 'slot_not_found'; end if;
  if v_slot.status = 'blocked' then return; end if;

  -- If booked, auto-cancel the linked appointment
  if v_slot.status = 'booked' then
    select * into v_appt
    from public.appointments
    where slot_id = p_slot_id
      and status in ('confirmed'::public.appointment_status, 'pending'::public.appointment_status)
    limit 1;

    if found then
      update public.appointments
      set status     = 'cancelled'::public.appointment_status,
          notes      = 'Doctor blocked this slot' || coalesce(': ' || p_reason, ''),
          updated_at = now()
      where id = v_appt.id;

      -- Notify patient
      insert into public.in_app_notifications
        (user_id, type, title, body, payload)
      values (
        v_appt.patient_id,
        'slot_auto_cancelled',
        'Appointment Cancelled',
        'Your appointment on ' ||
          to_char(v_slot.slot_date, 'Mon DD') || ' at ' ||
          to_char(v_slot.start_time, 'HH12:MI AM') ||
          ' was cancelled because your doctor is no longer available.',
        jsonb_build_object('appointment_id', v_appt.id, 'slot_id', p_slot_id)
      );
    end if;
  end if;

  update public.doctor_slots
  set status = 'blocked', blocked_reason = p_reason, updated_at = now()
  where id = p_slot_id;
end;
$$;

grant execute on function public.block_doctor_slot(uuid, text) to authenticated;

-- ── 13. Mark follow-up (doctor only) ─────────────────────────────────────────
-- Creates a follow_up_pending appointment. Patient later books a slot for it.

create or replace function public.mark_follow_up(
  p_appointment_id uuid,
  p_reason         text default null
)
returns uuid  -- new follow-up appointment id
language plpgsql
security definer
set search_path = public
as $$
declare
  v_doctor_id uuid := auth.uid();
  v_appt      public.appointments;
  v_fu_id     uuid;
begin
  select * into v_appt
  from public.appointments
  where id = p_appointment_id and doctor_id = v_doctor_id;

  if not found then raise exception 'appointment_not_found'; end if;

  if v_appt.status <> 'completed'::public.appointment_status then
    raise exception 'appointment_not_completed';
  end if;

  -- Prevent duplicate follow-ups
  if exists (
    select 1 from public.appointments
    where parent_appointment_id = p_appointment_id and is_follow_up = true
  ) then
    raise exception 'follow_up_already_exists';
  end if;

  insert into public.appointments (
    patient_id, doctor_id,
    starts_at, ends_at,
    status, reason, notes, created_by,
    is_follow_up, parent_appointment_id
  ) values (
    v_appt.patient_id,
    v_doctor_id,
    now(),    -- placeholder; updated when patient books a slot
    now() + interval '30 minutes',
    'follow_up_pending'::public.appointment_status,
    p_reason,
    null,
    v_doctor_id,
    true,
    p_appointment_id
  )
  returning id into v_fu_id;

  -- Notify patient
  insert into public.in_app_notifications
    (user_id, type, title, body, payload)
  values (
    v_appt.patient_id,
    'follow_up_marked',
    'Follow-Up Recommended',
    'Your doctor has recommended a follow-up appointment. Book a slot at your convenience.',
    jsonb_build_object('follow_up_appointment_id', v_fu_id, 'parent_appointment_id', p_appointment_id)
  );

  return v_fu_id;
end;
$$;

grant execute on function public.mark_follow_up(uuid, text) to authenticated;

-- ── 14. Book a slot for an existing follow-up appointment ────────────────────

create or replace function public.book_follow_up_slot(
  p_follow_up_id uuid,
  p_slot_id      uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient_id uuid := auth.uid();
  v_appt       public.appointments;
  v_slot       public.doctor_slots;
begin
  select * into v_appt
  from public.appointments
  where id = p_follow_up_id and patient_id = v_patient_id
  for update;

  if not found then raise exception 'follow_up_not_found'; end if;
  if v_appt.status <> 'follow_up_pending'::public.appointment_status then
    raise exception 'not_a_pending_follow_up';
  end if;

  select * into v_slot
  from public.doctor_slots
  where id = p_slot_id and doctor_id = v_appt.doctor_id
  for update;

  if not found then raise exception 'slot_not_found'; end if;
  if v_slot.status <> 'available' then raise exception 'slot_not_available'; end if;

  update public.doctor_slots
  set status = 'booked', updated_at = now()
  where id = p_slot_id;

  update public.appointments
  set slot_id    = p_slot_id,
      starts_at  = (v_slot.slot_date + v_slot.start_time)::timestamptz,
      ends_at    = (v_slot.slot_date + v_slot.end_time)::timestamptz,
      status     = 'confirmed'::public.appointment_status,
      updated_at = now()
  where id = p_follow_up_id;

  -- Notify doctor
  insert into public.in_app_notifications
    (user_id, type, title, body, payload)
  values (
    v_appt.doctor_id,
    'appointment_booked',
    'Follow-Up Appointment Booked',
    'A patient has booked a follow-up for ' ||
      to_char(v_slot.slot_date, 'Mon DD') || ' at ' ||
      to_char(v_slot.start_time, 'HH12:MI AM'),
    jsonb_build_object('appointment_id', p_follow_up_id, 'slot_id', p_slot_id)
  );
end;
$$;

grant execute on function public.book_follow_up_slot(uuid, uuid) to authenticated;

commit;
