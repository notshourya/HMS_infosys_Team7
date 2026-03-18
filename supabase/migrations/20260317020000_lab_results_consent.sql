-- ============================================================
-- Lab Tests, Lab Results, Access Consent & Medical History
-- ============================================================

-- ── lab_tests ─────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS lab_tests (
  id                     UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id             UUID NOT NULL REFERENCES profiles(id),
  prescription_id        UUID REFERENCES prescriptions(id) ON DELETE SET NULL,
  prescription_item_id   UUID REFERENCES prescription_lab_tests(id) ON DELETE SET NULL,
  prescribing_doctor_id  UUID REFERENCES profiles(id),
  test_name              TEXT NOT NULL,
  collection_type        TEXT NOT NULL DEFAULT 'lab'
                           CHECK (collection_type IN ('lab','home_pickup')),
  scheduled_date         TIMESTAMPTZ NOT NULL,
  time_slot              TEXT,
  home_address           TEXT,
  send_to_doctor         BOOLEAN NOT NULL DEFAULT false,
  estimated_turnaround   TEXT,
  status                 TEXT NOT NULL DEFAULT 'booked'
                           CHECK (status IN ('booked','sample_collected','processing','results_ready','delivered','cancelled')),
  payment_status         TEXT NOT NULL DEFAULT 'pending'
                           CHECK (payment_status IN ('pending','paid','refunded','failed')),
  created_at             TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at             TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_lab_tests_patient      ON lab_tests(patient_id);
CREATE INDEX IF NOT EXISTS idx_lab_tests_prescription ON lab_tests(prescription_id);

ALTER TABLE lab_tests ENABLE ROW LEVEL SECURITY;

CREATE POLICY "patient_read_own_lab_tests" ON lab_tests
  FOR SELECT TO authenticated USING (patient_id = auth.uid());

CREATE POLICY "patient_insert_lab_tests" ON lab_tests
  FOR INSERT TO authenticated WITH CHECK (patient_id = auth.uid());

CREATE POLICY "doctor_read_prescribed_lab_tests" ON lab_tests
  FOR SELECT TO authenticated USING (prescribing_doctor_id = auth.uid());

CREATE POLICY "lab_staff_read_lab_tests" ON lab_tests
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM user_role_assignments ra
    WHERE ra.user_id = auth.uid() AND ra.role = 'lab_staff' AND ra.is_active = true
  ));

CREATE POLICY "lab_staff_update_lab_tests" ON lab_tests
  FOR UPDATE TO authenticated
  USING (EXISTS (
    SELECT 1 FROM user_role_assignments ra
    WHERE ra.user_id = auth.uid() AND ra.role = 'lab_staff' AND ra.is_active = true
  ));

CREATE POLICY "service_role_all_lab_tests" ON lab_tests
  FOR ALL TO service_role USING (true) WITH CHECK (true);

-- ── lab_results ───────────────────────────────────────────
CREATE TABLE IF NOT EXISTS lab_results (
  id                     UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  lab_test_id            UUID NOT NULL REFERENCES lab_tests(id) ON DELETE CASCADE,
  patient_id             UUID NOT NULL REFERENCES profiles(id),
  prescribing_doctor_id  UUID REFERENCES profiles(id),
  result_summary         JSONB,        -- array of {parameter, value, unit, reference_range, flag}
  pdf_path               TEXT,         -- Storage path (plain — bucket is private)
  delivered_to_patient_at TIMESTAMPTZ,
  delivered_to_doctor_at  TIMESTAMPTZ,
  created_at             TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at             TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_lab_results_patient     ON lab_results(patient_id);
CREATE INDEX IF NOT EXISTS idx_lab_results_lab_test    ON lab_results(lab_test_id);

-- ── lab_result_access_requests ────────────────────────────
-- Doctor requests access to a specific lab result (default: NO).
CREATE TABLE IF NOT EXISTS lab_result_access_requests (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  lab_result_id   UUID NOT NULL REFERENCES lab_results(id) ON DELETE CASCADE,
  lab_test_id     UUID NOT NULL REFERENCES lab_tests(id)   ON DELETE CASCADE,
  patient_id      UUID NOT NULL REFERENCES profiles(id),
  doctor_id       UUID NOT NULL REFERENCES profiles(id),
  reason          TEXT,
  status          TEXT NOT NULL DEFAULT 'pending'
                    CHECK (status IN ('pending','approved','denied','cancelled')),
  requested_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  responded_at    TIMESTAMPTZ,
  UNIQUE (lab_result_id, doctor_id)
);

CREATE INDEX IF NOT EXISTS idx_lab_access_patient ON lab_result_access_requests(patient_id);
CREATE INDEX IF NOT EXISTS idx_lab_access_doctor  ON lab_result_access_requests(doctor_id);

-- ── medical_history_entries ───────────────────────────────
-- Option B: summary only — test name, date, ordering doctor.
-- Auto-populated when a lab result is created.
CREATE TABLE IF NOT EXISTS medical_history_entries (
  id                   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id           UUID NOT NULL REFERENCES profiles(id),
  event_type           TEXT NOT NULL DEFAULT 'lab_result'
                         CHECK (event_type IN ('lab_result','prescription','procedure','diagnosis')),
  title                TEXT NOT NULL,   -- e.g. "CBC (Complete Blood Count)"
  summary              TEXT,            -- e.g. "3 parameters, 1 abnormal"
  event_date           TIMESTAMPTZ NOT NULL,
  ordering_doctor_id   UUID REFERENCES profiles(id),
  prescription_id      UUID REFERENCES prescriptions(id),
  lab_result_id        UUID REFERENCES lab_results(id),
  created_at           TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_med_history_patient ON medical_history_entries(patient_id);

-- ── updated_at trigger for lab_results ───────────────────
CREATE OR REPLACE FUNCTION update_lab_results_updated_at()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN NEW.updated_at = NOW(); RETURN NEW; END; $$;

DROP TRIGGER IF EXISTS trg_lab_results_updated_at ON lab_results;
CREATE TRIGGER trg_lab_results_updated_at
  BEFORE UPDATE ON lab_results
  FOR EACH ROW EXECUTE FUNCTION update_lab_results_updated_at();

-- ── RLS ──────────────────────────────────────────────────
ALTER TABLE lab_results ENABLE ROW LEVEL SECURITY;
ALTER TABLE lab_result_access_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE medical_history_entries ENABLE ROW LEVEL SECURITY;

-- lab_results: patient reads own; lab staff inserts; doctor reads if approved
CREATE POLICY "patient_read_own_lab_results" ON lab_results
  FOR SELECT TO authenticated
  USING (patient_id = auth.uid());

CREATE POLICY "doctor_read_approved_lab_results" ON lab_results
  FOR SELECT TO authenticated
  USING (
    prescribing_doctor_id = auth.uid()
    AND EXISTS (
      SELECT 1 FROM lab_result_access_requests r
      WHERE r.lab_result_id = id
        AND r.doctor_id = auth.uid()
        AND r.status = 'approved'
    )
  );

CREATE POLICY "lab_staff_insert_lab_results" ON lab_results
  FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM user_role_assignments ra
      WHERE ra.user_id = auth.uid() AND ra.role = 'lab_staff' AND ra.is_active = true
    )
  );

CREATE POLICY "lab_staff_update_lab_results" ON lab_results
  FOR UPDATE TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM user_role_assignments ra
      WHERE ra.user_id = auth.uid() AND ra.role = 'lab_staff' AND ra.is_active = true
    )
  );

CREATE POLICY "service_role_all_lab_results" ON lab_results
  FOR ALL TO service_role USING (true) WITH CHECK (true);

-- lab_result_access_requests: doctor inserts own requests; patient reads/updates own
CREATE POLICY "doctor_insert_access_request" ON lab_result_access_requests
  FOR INSERT TO authenticated
  WITH CHECK (doctor_id = auth.uid());

CREATE POLICY "doctor_read_own_requests" ON lab_result_access_requests
  FOR SELECT TO authenticated
  USING (doctor_id = auth.uid() OR patient_id = auth.uid());

CREATE POLICY "patient_update_access_request" ON lab_result_access_requests
  FOR UPDATE TO authenticated
  USING (patient_id = auth.uid());

CREATE POLICY "service_role_all_access_requests" ON lab_result_access_requests
  FOR ALL TO service_role USING (true) WITH CHECK (true);

-- medical_history_entries: patient reads own
CREATE POLICY "patient_read_own_history" ON medical_history_entries
  FOR SELECT TO authenticated
  USING (patient_id = auth.uid());

CREATE POLICY "system_insert_history" ON medical_history_entries
  FOR INSERT TO authenticated
  WITH CHECK (
    patient_id = auth.uid()
    OR EXISTS (
      SELECT 1 FROM user_role_assignments ra
      WHERE ra.user_id = auth.uid() AND ra.role IN ('lab_staff','doctor') AND ra.is_active = true
    )
  );

CREATE POLICY "service_role_all_history" ON medical_history_entries
  FOR ALL TO service_role USING (true) WITH CHECK (true);

-- Admin read-all
CREATE POLICY "admin_read_lab_results" ON lab_results
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM user_role_assignments r
    WHERE r.user_id = auth.uid() AND r.role = 'admin' AND r.is_active = true
  ));
