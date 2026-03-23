-- ============================================================
-- Lab Test Notifications for Lab Staff
-- ============================================================

-- 1. Add new notification type values
ALTER TYPE public.notification_type ADD VALUE IF NOT EXISTS 'lab_test_booked';
ALTER TYPE public.notification_type ADD VALUE IF NOT EXISTS 'lab_test_cancelled';
ALTER TYPE public.notification_type ADD VALUE IF NOT EXISTS 'lab_test_rescheduled';

-- 2. Add INSERT policy so SECURITY DEFINER trigger can write notifications for lab staff
DROP POLICY IF EXISTS "system_insert_lab_notifications" ON public.in_app_notifications;
CREATE POLICY "system_insert_lab_notifications" ON public.in_app_notifications
    FOR INSERT
    WITH CHECK (true);   -- trigger runs as SECURITY DEFINER, RLS bypassed by that role

-- 3. Trigger function: notify ALL active lab staff on insert or relevant update
CREATE OR REPLACE FUNCTION public.notify_lab_staff_on_test_change()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_staff         RECORD;
    v_patient_name  TEXT;
    v_title         TEXT;
    v_body          TEXT;
    v_notif_type    public.notification_type;
    v_collection    TEXT;
BEGIN
    -- Resolve patient display name
    SELECT COALESCE(full_name, 'Unknown Patient')
    INTO   v_patient_name
    FROM   profiles
    WHERE  id = NEW.patient_id;

    -- Human-readable collection label
    v_collection := CASE
        WHEN NEW.collection_type IN ('home', 'home_pickup') THEN ' · Home Collection'
        ELSE ' · At Lab'
    END;

    -- Decide notification type and message
    IF TG_OP = 'INSERT' THEN
        v_notif_type := 'lab_test_booked';
        v_title := 'New Test Booked';
        v_body  := v_patient_name || ' — ' || NEW.test_name
                   || ' on ' || to_char(NEW.scheduled_date AT TIME ZONE 'UTC', 'Mon DD')
                   || v_collection;

    ELSIF TG_OP = 'UPDATE' THEN
        IF NEW.status = 'cancelled' AND OLD.status <> 'cancelled' THEN
            v_notif_type := 'lab_test_cancelled';
            v_title := 'Test Cancelled';
            v_body  := v_patient_name || ' cancelled ' || NEW.test_name || '.';

        ELSIF (NEW.scheduled_date <> OLD.scheduled_date)
           OR (NEW.time_slot IS DISTINCT FROM OLD.time_slot) THEN
            v_notif_type := 'lab_test_rescheduled';
            v_title := 'Test Rescheduled';
            v_body  := v_patient_name || ' rescheduled ' || NEW.test_name
                       || ' to ' || to_char(NEW.scheduled_date AT TIME ZONE 'UTC', 'Mon DD')
                       || COALESCE(' at ' || NEW.time_slot, '');
        ELSE
            RETURN NEW;  -- nothing notification-worthy changed
        END IF;
    ELSE
        RETURN NEW;
    END IF;

    -- Fan out to every active lab staff member
    FOR v_staff IN
        SELECT ura.user_id
        FROM   user_role_assignments ura
        WHERE  ura.role      = 'lab_staff'
          AND  ura.is_active = true
    LOOP
        INSERT INTO in_app_notifications (user_id, type, title, body, payload)
        VALUES (
            v_staff.user_id,
            v_notif_type,
            v_title,
            v_body,
            jsonb_build_object(
                'lab_test_id', NEW.id,
                'patient_id',  NEW.patient_id
            )
        );
    END LOOP;

    RETURN NEW;
END;
$$;

-- 4. Attach trigger
DROP TRIGGER IF EXISTS trg_lab_test_notify ON public.lab_tests;
CREATE TRIGGER trg_lab_test_notify
    AFTER INSERT OR UPDATE ON public.lab_tests
    FOR EACH ROW
    EXECUTE FUNCTION public.notify_lab_staff_on_test_change();
