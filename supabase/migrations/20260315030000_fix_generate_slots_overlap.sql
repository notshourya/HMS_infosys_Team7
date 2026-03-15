-- Fix: generate_slots_for_template was skipping duplicate check only by template_id.
-- If a doctor already has a slot at the same date+time from any source (prior template,
-- manual creation), the exclusion constraint "doctor_slots_no_overlap" fires.
-- Fix: skip insertion if ANY slot for that doctor already exists at that date+start_time.

create or replace function public.generate_slots_for_template(
  p_template_id uuid,
  p_from_date   date default current_date,
  p_weeks       int  default 8
)
returns int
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

  -- Begin on the Monday of p_from_date or effective_from, whichever is later
  v_week_start := greatest(
    p_from_date - (extract(isodow from p_from_date)::int - 1),
    coalesce(v_template.effective_from, p_from_date)
  );
  v_horizon := v_week_start + (p_weeks * 7);

  for v_rule in select * from jsonb_array_elements(v_template.slot_rules)
  loop
    v_start_time := (v_rule->>'start_time')::time;
    v_end_time   := (v_rule->>'end_time')::time;

    declare
      v_dow int := (v_rule->>'day_of_week')::int;
      v_cur date := v_week_start;
    begin
      while v_cur < v_horizon loop
        v_slot_date := v_cur + (v_dow - 1);

        -- Skip past dates; skip if ANY slot already exists for this doctor at this date+time
        -- (prevents exclusion constraint violation from prior templates or manual slots)
        if v_slot_date >= p_from_date and not exists (
          select 1 from public.doctor_slots ds
          where ds.doctor_id  = v_template.doctor_id
            and ds.slot_date  = v_slot_date
            and ds.start_time = v_start_time
        ) then
          insert into public.doctor_slots
            (doctor_id, template_id, slot_date, start_time, end_time, status)
          values
            (v_template.doctor_id, p_template_id, v_slot_date, v_start_time, v_end_time, 'available');
          v_created := v_created + 1;
        end if;

        v_cur := v_cur + 7;
      end loop;
    end;
  end loop;

  return v_created;
end;
$$;

grant execute on function public.generate_slots_for_template(uuid, date, int) to authenticated;
