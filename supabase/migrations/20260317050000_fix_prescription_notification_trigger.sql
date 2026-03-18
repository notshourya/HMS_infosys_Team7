-- ============================================================
-- Fix prescription notification trigger
-- The original trigger referenced a non-existent column.
-- Drop and recreate with correct column references.
-- ============================================================

-- Drop the broken trigger and function
DROP TRIGGER IF EXISTS trg_notify_prescription ON public.prescriptions;
DROP FUNCTION IF EXISTS public.notify_patient_on_prescription();

-- Ensure the enum value exists (safe to run multiple times)
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_enum
        WHERE enumtypid = 'public.notification_type'::regtype
          AND enumlabel = 'prescription_created'
    ) THEN
        ALTER TYPE public.notification_type ADD VALUE 'prescription_created';
    END IF;
END $$;

-- Recreate the trigger function with correct column references
CREATE OR REPLACE FUNCTION public.notify_patient_on_prescription()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER AS $$
BEGIN
    INSERT INTO public.in_app_notifications (user_id, type, title, body, payload)
    VALUES (
        NEW.patient_id,
        'prescription_created',
        'New Prescription Issued',
        'Your doctor has issued a new prescription. Open the Prescriptions tab to view it.',
        jsonb_build_object('prescription_id', NEW.id)
    );
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_notify_prescription
    AFTER INSERT ON public.prescriptions
    FOR EACH ROW
    EXECUTE FUNCTION public.notify_patient_on_prescription();
