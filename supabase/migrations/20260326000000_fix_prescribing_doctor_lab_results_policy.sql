-- Fix: prescribing doctor should be able to read lab_results immediately
-- when `lab_results.prescribing_doctor_id = auth.uid()`.
--
-- Current policy required an approved `lab_result_access_requests` row,
-- but the "auto-send to prescribing doctor" consent flow (`lab_tests.send_to_doctor=true`)
-- does not create/approve an access request. Result: the patient can read,
-- but the prescribing doctor cannot fetch/decrypt (and the PDF never loads).

DROP POLICY IF EXISTS "doctor_read_approved_lab_results" ON lab_results;

-- Allow read access when:
-- 1) This doctor is the prescribing doctor (patient consent via `send_to_doctor`),
-- 2) OR the patient explicitly approved an access request row for this doctor.
CREATE POLICY "doctor_read_approved_lab_results" ON lab_results
  FOR SELECT TO authenticated
  USING (
    prescribing_doctor_id = auth.uid()
    OR EXISTS (
      SELECT 1 FROM lab_result_access_requests r
      WHERE r.lab_result_id = id
        AND r.doctor_id = auth.uid()
        AND r.status = 'approved'
    )
  );

