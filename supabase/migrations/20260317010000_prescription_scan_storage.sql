-- ============================================================
-- Prescription Scan Storage
-- Adds encrypted scan support to prescriptions.
-- Scan ciphertext lives in Storage bucket 'prescriptions'.
-- Symmetric key lives in this row, protected by existing RLS.
-- ============================================================

-- Add scan columns to prescriptions
ALTER TABLE prescriptions
  ADD COLUMN IF NOT EXISTS scan_path TEXT,
  ADD COLUMN IF NOT EXISTS scan_key  TEXT;  -- base64 AES-256-GCM symmetric key

-- ── Storage bucket (created via Supabase dashboard or CLI) ───
-- Bucket name: prescriptions (already defined in SupabaseConfig)
-- This migration sets Storage RLS policies via SQL.

-- Allow authenticated users to upload to their own path
-- Path convention: {userId}/{prescriptionId}.enc
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'prescriptions',
  'prescriptions',
  false,
  10485760,  -- 10 MB limit per scan
  ARRAY['application/octet-stream', 'image/jpeg', 'image/png', 'application/pdf']
)
ON CONFLICT (id) DO NOTHING;

-- Doctors can upload scans for their prescriptions
CREATE POLICY "doctors_upload_prescription_scan" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'prescriptions'
    AND EXISTS (
      SELECT 1 FROM prescriptions p
      WHERE p.id::text = (storage.foldername(name))[2]
        AND p.doctor_id = auth.uid()
    )
  );

-- Patients and doctors can download their prescription scans
CREATE POLICY "read_own_prescription_scan" ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'prescriptions'
    AND EXISTS (
      SELECT 1 FROM prescriptions p
      WHERE p.id::text = (storage.foldername(name))[2]
        AND (p.patient_id = auth.uid() OR p.doctor_id = auth.uid())
    )
  );

-- Service role bypass
CREATE POLICY "service_role_prescription_scans" ON storage.objects
  FOR ALL TO service_role
  USING (bucket_id = 'prescriptions')
  WITH CHECK (bucket_id = 'prescriptions');
