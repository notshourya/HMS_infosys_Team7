-- ============================================================
-- Prescription System
-- Structured prescriptions with medications + lab tests.
-- No client-side encryption — access controlled via RLS.
-- ============================================================

-- ── prescriptions ────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS prescriptions (
  id                    UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  appointment_id        UUID REFERENCES appointments(id) ON DELETE SET NULL,
  doctor_id             UUID NOT NULL REFERENCES profiles(id),
  patient_id            UUID NOT NULL REFERENCES profiles(id),
  diagnosis             TEXT,
  doctor_notes          TEXT,
  valid_until           TIMESTAMPTZ NOT NULL,
  status                TEXT NOT NULL DEFAULT 'active'
                          CHECK (status IN ('active', 'expired', 'superseded')),
  version               INT NOT NULL DEFAULT 1,
  parent_prescription_id UUID REFERENCES prescriptions(id),
  created_at            TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at            TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ── prescription_medications ─────────────────────────────────
CREATE TABLE IF NOT EXISTS prescription_medications (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  prescription_id  UUID NOT NULL REFERENCES prescriptions(id) ON DELETE CASCADE,
  medication_name  TEXT NOT NULL,
  dosage           TEXT NOT NULL DEFAULT '',
  frequency        TEXT NOT NULL DEFAULT '',
  frequency_per_day INT,
  duration_days    INT,
  total_quantity   INT,
  instructions     TEXT,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ── prescription_lab_tests ───────────────────────────────────
CREATE TABLE IF NOT EXISTS prescription_lab_tests (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  prescription_id  UUID NOT NULL REFERENCES prescriptions(id) ON DELETE CASCADE,
  test_name        TEXT NOT NULL,
  instructions     TEXT,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ── indexes ──────────────────────────────────────────────────
CREATE INDEX IF NOT EXISTS idx_prescriptions_patient   ON prescriptions(patient_id);
CREATE INDEX IF NOT EXISTS idx_prescriptions_doctor    ON prescriptions(doctor_id);
CREATE INDEX IF NOT EXISTS idx_rx_meds_prescription    ON prescription_medications(prescription_id);
CREATE INDEX IF NOT EXISTS idx_rx_labs_prescription    ON prescription_lab_tests(prescription_id);

-- ── updated_at trigger ───────────────────────────────────────
CREATE OR REPLACE FUNCTION update_prescriptions_updated_at()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN NEW.updated_at = NOW(); RETURN NEW; END; $$;

DROP TRIGGER IF EXISTS trg_prescriptions_updated_at ON prescriptions;
CREATE TRIGGER trg_prescriptions_updated_at
  BEFORE UPDATE ON prescriptions
  FOR EACH ROW EXECUTE FUNCTION update_prescriptions_updated_at();

-- ── auto-expire prescriptions ────────────────────────────────
CREATE OR REPLACE FUNCTION expire_prescriptions()
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  UPDATE prescriptions
  SET status = 'expired', updated_at = NOW()
  WHERE status = 'active' AND valid_until < NOW();
END; $$;

-- ── RLS ──────────────────────────────────────────────────────
ALTER TABLE prescriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE prescription_medications ENABLE ROW LEVEL SECURITY;
ALTER TABLE prescription_lab_tests ENABLE ROW LEVEL SECURITY;

-- Doctors can insert prescriptions for their patients
CREATE POLICY "doctors_insert_prescriptions" ON prescriptions
  FOR INSERT TO authenticated
  WITH CHECK (doctor_id = auth.uid());

-- Doctors can update their own prescriptions (e.g. supersede)
CREATE POLICY "doctors_update_prescriptions" ON prescriptions
  FOR UPDATE TO authenticated
  USING (doctor_id = auth.uid());

-- Patients can read their own prescriptions; doctors can read prescriptions they wrote
CREATE POLICY "read_own_prescriptions" ON prescriptions
  FOR SELECT TO authenticated
  USING (patient_id = auth.uid() OR doctor_id = auth.uid());

-- Service role bypasses all RLS (used by edge functions)
CREATE POLICY "service_role_all_prescriptions" ON prescriptions
  FOR ALL TO service_role USING (true) WITH CHECK (true);

-- prescription_medications: inherit access from parent prescription
CREATE POLICY "read_prescription_medications" ON prescription_medications
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM prescriptions p
    WHERE p.id = prescription_id
      AND (p.patient_id = auth.uid() OR p.doctor_id = auth.uid())
  ));

CREATE POLICY "insert_prescription_medications" ON prescription_medications
  FOR INSERT TO authenticated
  WITH CHECK (EXISTS (
    SELECT 1 FROM prescriptions p
    WHERE p.id = prescription_id AND p.doctor_id = auth.uid()
  ));

CREATE POLICY "service_role_all_rx_meds" ON prescription_medications
  FOR ALL TO service_role USING (true) WITH CHECK (true);

-- prescription_lab_tests: inherit access from parent prescription
CREATE POLICY "read_prescription_lab_tests" ON prescription_lab_tests
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM prescriptions p
    WHERE p.id = prescription_id
      AND (p.patient_id = auth.uid() OR p.doctor_id = auth.uid())
  ));

CREATE POLICY "insert_prescription_lab_tests" ON prescription_lab_tests
  FOR INSERT TO authenticated
  WITH CHECK (EXISTS (
    SELECT 1 FROM prescriptions p
    WHERE p.id = prescription_id AND p.doctor_id = auth.uid()
  ));

CREATE POLICY "service_role_all_rx_labs" ON prescription_lab_tests
  FOR ALL TO service_role USING (true) WITH CHECK (true);

-- Admin read-all
CREATE POLICY "admin_read_prescriptions" ON prescriptions
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM user_role_assignments r
    WHERE r.user_id = auth.uid() AND r.role = 'admin' AND r.is_active = true
  ));
