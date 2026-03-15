-- Fix: generate_slots_for_template was missing GRANT EXECUTE.
-- Without this, admin approval silently failed to generate any slots,
-- so patients never saw the newly approved schedule.

grant execute on function public.generate_slots_for_template(uuid, date, int) to authenticated;
