-- ============================================================
-- Patient Medical Records Backend Foundation
-- - Adds consent/request tables for doctor access workflows
-- - Adds private medical-records storage bucket + RLS
-- - Allows document uploads in medical_history_entries
-- - Lets doctors read shared medical-history rows when consent exists
-- ============================================================

-- ── consent_grants ───────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.consent_grants (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id     UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  doctor_id      UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  appointment_id UUID REFERENCES public.appointments(id) ON DELETE SET NULL,
  level          TEXT NOT NULL DEFAULT 'selected'
                   CHECK (level IN ('none', 'selected', 'full_access')),
  scope          TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[]
                   CHECK (scope <@ ARRAY['medical_history', 'prescriptions', 'test_results']::TEXT[]),
  granted_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  revoked_at     TIMESTAMPTZ,
  is_active      BOOLEAN NOT NULL DEFAULT true,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_consent_grants_patient_doctor
  ON public.consent_grants (patient_id, doctor_id);

CREATE INDEX IF NOT EXISTS idx_consent_grants_active_lookup
  ON public.consent_grants (patient_id, doctor_id, appointment_id)
  WHERE is_active = true AND revoked_at IS NULL;

ALTER TABLE public.consent_grants ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "patient_read_own_consent_grants" ON public.consent_grants;
CREATE POLICY "patient_read_own_consent_grants"
ON public.consent_grants FOR SELECT
TO authenticated
USING (patient_id = auth.uid());

DROP POLICY IF EXISTS "doctor_read_granted_consents" ON public.consent_grants;
CREATE POLICY "doctor_read_granted_consents"
ON public.consent_grants FOR SELECT
TO authenticated
USING (doctor_id = auth.uid());

DROP POLICY IF EXISTS "patient_insert_own_consent_grants" ON public.consent_grants;
CREATE POLICY "patient_insert_own_consent_grants"
ON public.consent_grants FOR INSERT
TO authenticated
WITH CHECK (patient_id = auth.uid());

DROP POLICY IF EXISTS "patient_update_own_consent_grants" ON public.consent_grants;
CREATE POLICY "patient_update_own_consent_grants"
ON public.consent_grants FOR UPDATE
TO authenticated
USING (patient_id = auth.uid())
WITH CHECK (patient_id = auth.uid());

DROP POLICY IF EXISTS "service_role_all_consent_grants" ON public.consent_grants;
CREATE POLICY "service_role_all_consent_grants"
ON public.consent_grants FOR ALL
TO service_role
USING (true)
WITH CHECK (true);

-- ── medical_history_access_requests ─────────────────────────
CREATE TABLE IF NOT EXISTS public.medical_history_access_requests (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id     UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  doctor_id      UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  appointment_id UUID REFERENCES public.appointments(id) ON DELETE SET NULL,
  scopes         TEXT[] NOT NULL DEFAULT ARRAY['medical_history']::TEXT[]
                   CHECK (scopes <@ ARRAY['medical_history', 'prescriptions', 'test_results']::TEXT[]),
  reason         TEXT,
  status         TEXT NOT NULL DEFAULT 'pending'
                   CHECK (status IN ('pending', 'approved', 'denied', 'cancelled')),
  requested_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  responded_at   TIMESTAMPTZ,
  response_note  TEXT,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_med_history_access_requests_patient
  ON public.medical_history_access_requests (patient_id, status, requested_at DESC);

CREATE INDEX IF NOT EXISTS idx_med_history_access_requests_doctor
  ON public.medical_history_access_requests (doctor_id, status, requested_at DESC);

ALTER TABLE public.medical_history_access_requests ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "patient_read_own_medical_history_requests" ON public.medical_history_access_requests;
CREATE POLICY "patient_read_own_medical_history_requests"
ON public.medical_history_access_requests FOR SELECT
TO authenticated
USING (patient_id = auth.uid());

DROP POLICY IF EXISTS "doctor_read_own_medical_history_requests" ON public.medical_history_access_requests;
CREATE POLICY "doctor_read_own_medical_history_requests"
ON public.medical_history_access_requests FOR SELECT
TO authenticated
USING (doctor_id = auth.uid());

DROP POLICY IF EXISTS "doctor_insert_own_medical_history_requests" ON public.medical_history_access_requests;
CREATE POLICY "doctor_insert_own_medical_history_requests"
ON public.medical_history_access_requests FOR INSERT
TO authenticated
WITH CHECK (doctor_id = auth.uid());

DROP POLICY IF EXISTS "patient_update_own_medical_history_requests" ON public.medical_history_access_requests;
CREATE POLICY "patient_update_own_medical_history_requests"
ON public.medical_history_access_requests FOR UPDATE
TO authenticated
USING (patient_id = auth.uid())
WITH CHECK (patient_id = auth.uid());

DROP POLICY IF EXISTS "service_role_all_medical_history_requests" ON public.medical_history_access_requests;
CREATE POLICY "service_role_all_medical_history_requests"
ON public.medical_history_access_requests FOR ALL
TO service_role
USING (true)
WITH CHECK (true);

-- ── shared updated_at trigger ───────────────────────────────
CREATE OR REPLACE FUNCTION public.set_medical_access_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_consent_grants_updated_at ON public.consent_grants;
CREATE TRIGGER trg_consent_grants_updated_at
BEFORE UPDATE ON public.consent_grants
FOR EACH ROW
EXECUTE FUNCTION public.set_medical_access_updated_at();

DROP TRIGGER IF EXISTS trg_medical_history_access_requests_updated_at ON public.medical_history_access_requests;
CREATE TRIGGER trg_medical_history_access_requests_updated_at
BEFORE UPDATE ON public.medical_history_access_requests
FOR EACH ROW
EXECUTE FUNCTION public.set_medical_access_updated_at();

-- ── medical_history_entries event types + shared read policy ─
ALTER TABLE public.medical_history_entries
  DROP CONSTRAINT IF EXISTS medical_history_entries_event_type_check;

ALTER TABLE public.medical_history_entries
  ADD CONSTRAINT medical_history_entries_event_type_check
  CHECK (event_type IN ('lab_result', 'prescription', 'procedure', 'diagnosis', 'document_upload'));

DROP POLICY IF EXISTS "doctor_read_shared_history" ON public.medical_history_entries;
CREATE POLICY "doctor_read_shared_history"
ON public.medical_history_entries FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.consent_grants cg
    WHERE cg.patient_id = medical_history_entries.patient_id
      AND cg.doctor_id = auth.uid()
      AND cg.is_active = true
      AND cg.revoked_at IS NULL
      AND (
        cg.level = 'full_access'
        OR 'medical_history' = ANY (cg.scope)
      )
      AND (
        cg.appointment_id IS NULL
        OR EXISTS (
          SELECT 1
          FROM public.appointments a
          WHERE a.id = cg.appointment_id
            AND a.patient_id = medical_history_entries.patient_id
            AND a.doctor_id = auth.uid()
        )
      )
  )
);

-- ── private medical-records bucket ──────────────────────────
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'medical-records',
  'medical-records',
  false,
  52428800,
  ARRAY['application/octet-stream', 'image/jpeg', 'image/png', 'application/pdf']
)
ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS "patients_upload_medical_records" ON storage.objects;
CREATE POLICY "patients_upload_medical_records"
ON storage.objects FOR INSERT
TO authenticated
WITH CHECK (
  bucket_id = 'medical-records'
  AND (storage.foldername(name))[1] = auth.uid()::text
);

DROP POLICY IF EXISTS "patients_read_own_medical_records" ON storage.objects;
CREATE POLICY "patients_read_own_medical_records"
ON storage.objects FOR SELECT
TO authenticated
USING (
  bucket_id = 'medical-records'
  AND (storage.foldername(name))[1] = auth.uid()::text
);

DROP POLICY IF EXISTS "patients_update_own_medical_records" ON storage.objects;
CREATE POLICY "patients_update_own_medical_records"
ON storage.objects FOR UPDATE
TO authenticated
USING (
  bucket_id = 'medical-records'
  AND (storage.foldername(name))[1] = auth.uid()::text
)
WITH CHECK (
  bucket_id = 'medical-records'
  AND (storage.foldername(name))[1] = auth.uid()::text
);

DROP POLICY IF EXISTS "patients_delete_own_medical_records" ON storage.objects;
CREATE POLICY "patients_delete_own_medical_records"
ON storage.objects FOR DELETE
TO authenticated
USING (
  bucket_id = 'medical-records'
  AND (storage.foldername(name))[1] = auth.uid()::text
);

DROP POLICY IF EXISTS "doctors_read_shared_medical_records" ON storage.objects;
CREATE POLICY "doctors_read_shared_medical_records"
ON storage.objects FOR SELECT
TO authenticated
USING (
  bucket_id = 'medical-records'
  AND EXISTS (
    SELECT 1
    FROM public.consent_grants cg
    WHERE cg.patient_id::text = (storage.foldername(name))[1]
      AND cg.doctor_id = auth.uid()
      AND cg.is_active = true
      AND cg.revoked_at IS NULL
      AND (
        cg.level = 'full_access'
        OR 'medical_history' = ANY (cg.scope)
      )
      AND (
        cg.appointment_id IS NULL
        OR EXISTS (
          SELECT 1
          FROM public.appointments a
          WHERE a.id = cg.appointment_id
            AND a.patient_id::text = (storage.foldername(name))[1]
            AND a.doctor_id = auth.uid()
        )
      )
  )
);

DROP POLICY IF EXISTS "service_role_medical_records" ON storage.objects;
CREATE POLICY "service_role_medical_records"
ON storage.objects FOR ALL
TO service_role
USING (bucket_id = 'medical-records')
WITH CHECK (bucket_id = 'medical-records');
