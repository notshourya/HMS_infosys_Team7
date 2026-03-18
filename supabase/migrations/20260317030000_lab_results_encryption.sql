-- ============================================================
-- Lab Results E2EE Encryption + Audit Log
-- ============================================================

-- 1. Extend lab_results with per-recipient key columns
ALTER TABLE lab_results
  ADD COLUMN IF NOT EXISTS result_ciphertext   TEXT,
  ADD COLUMN IF NOT EXISTS patient_key         TEXT,
  ADD COLUMN IF NOT EXISTS doctor_key          TEXT,
  ADD COLUMN IF NOT EXISTS lab_key             TEXT,
  ADD COLUMN IF NOT EXISTS lab_key_deleted_at  TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS pdf_storage_path    TEXT;

-- 2. Create Storage bucket for encrypted PDF blobs
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('lab-results', 'lab-results', false, 52428800, ARRAY['application/octet-stream'])
ON CONFLICT (id) DO NOTHING;

-- Storage: lab staff can upload encrypted PDFs
DROP POLICY IF EXISTS "lab_staff_upload_results" ON storage.objects;
DROP POLICY IF EXISTS "users_read_lab_result_pdf" ON storage.objects;
CREATE POLICY "lab_staff_upload_results"
ON storage.objects FOR INSERT
TO authenticated
WITH CHECK (
  bucket_id = 'lab-results'
  AND EXISTS (
    SELECT 1 FROM user_role_assignments ra
    WHERE ra.user_id = auth.uid() AND ra.role = 'lab_staff' AND ra.is_active = true
  )
);

-- Storage: patients and doctors can download their own results; admin/lab can also read
CREATE POLICY "users_read_lab_result_pdf"
ON storage.objects FOR SELECT
TO authenticated
USING (
  bucket_id = 'lab-results'
  AND (
    (storage.foldername(name))[1] = auth.uid()::text
    OR EXISTS (
      SELECT 1 FROM user_role_assignments ra
      WHERE ra.user_id = auth.uid()
        AND ra.role IN ('lab_staff', 'admin', 'doctor')
        AND ra.is_active = true
    )
  )
);

-- 3. Create audit log table
CREATE TABLE IF NOT EXISTS lab_result_audit_log (
  id             UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
  lab_result_id  UUID         REFERENCES lab_results(id) ON DELETE CASCADE,
  lab_test_id    UUID         REFERENCES lab_tests(id),
  patient_id     UUID         NOT NULL REFERENCES profiles(id),
  actor_id       UUID         NOT NULL REFERENCES profiles(id),
  event_type     TEXT         NOT NULL CHECK (event_type IN (
                   'uploaded', 'patient_viewed', 'doctor_viewed',
                   'key_deleted', 'access_requested', 'access_approved', 'access_denied'
                 )),
  metadata       JSONB,
  created_at     TIMESTAMPTZ  DEFAULT now()
);

-- 4. RLS for audit log
ALTER TABLE lab_result_audit_log ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "lab_audit_select" ON lab_result_audit_log;
DROP POLICY IF EXISTS "lab_audit_insert" ON lab_result_audit_log;
DROP POLICY IF EXISTS "service_role_all_audit" ON lab_result_audit_log;

-- Actor sees their own events; patient sees events for their results; admin sees all
CREATE POLICY "lab_audit_select"
ON lab_result_audit_log FOR SELECT
TO authenticated
USING (
  actor_id = auth.uid()
  OR patient_id = auth.uid()
  OR EXISTS (
    SELECT 1 FROM user_role_assignments ra
    WHERE ra.user_id = auth.uid() AND ra.role = 'admin' AND ra.is_active = true
  )
);

CREATE POLICY "lab_audit_insert"
ON lab_result_audit_log FOR INSERT
TO authenticated
WITH CHECK (actor_id = auth.uid());

CREATE POLICY "service_role_all_audit"
ON lab_result_audit_log FOR ALL
TO service_role USING (true) WITH CHECK (true);
