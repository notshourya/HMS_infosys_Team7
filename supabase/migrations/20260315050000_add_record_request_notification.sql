-- Add record_access_requested notification type so doctors can request
-- patients grant them access to medical records from the appointment card.

do $$ begin
  alter type public.notification_type add value if not exists 'record_access_requested';
exception when others then null;
end $$;
