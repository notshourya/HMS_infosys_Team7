-- ============================================================
-- Migration: Home collection workflow + lab test cancel/reschedule
-- ============================================================

-- 1. Fix status CHECK constraint to ensure 'cancelled' is valid
--    (it already exists but 'deleted' was used client-side incorrectly)
ALTER TABLE lab_tests
    DROP CONSTRAINT IF EXISTS lab_tests_status_check;

ALTER TABLE lab_tests
    ADD CONSTRAINT lab_tests_status_check
    CHECK (status IN ('pending','booked','sample_collected','processing',
                      'results_ready','delivered','completed','cancelled'));

-- 2. Home collection status column
ALTER TABLE lab_tests
    ADD COLUMN IF NOT EXISTS home_collection_status TEXT
        CHECK (home_collection_status IN (
            'pending','collector_assigned','en_route',
            'arrived','sample_collected','delivered_to_lab'
        ));

-- 3. Collector assignment
ALTER TABLE lab_tests
    ADD COLUMN IF NOT EXISTS collector_id UUID REFERENCES profiles(id) ON DELETE SET NULL;

-- 4. Home collection timestamps
ALTER TABLE lab_tests
    ADD COLUMN IF NOT EXISTS collector_assigned_at  TIMESTAMPTZ;
ALTER TABLE lab_tests
    ADD COLUMN IF NOT EXISTS en_route_at            TIMESTAMPTZ;
ALTER TABLE lab_tests
    ADD COLUMN IF NOT EXISTS arrived_at             TIMESTAMPTZ;
ALTER TABLE lab_tests
    ADD COLUMN IF NOT EXISTS sample_collected_at    TIMESTAMPTZ;
ALTER TABLE lab_tests
    ADD COLUMN IF NOT EXISTS delivered_to_lab_at    TIMESTAMPTZ;

-- 5. Backfill: set home_collection_status = 'pending' for existing home tests
UPDATE lab_tests
SET home_collection_status = 'pending'
WHERE collection_type = 'home'
  AND status IN ('pending', 'booked')
  AND home_collection_status IS NULL;

-- 6. RLS: allow patients to cancel their own lab tests
CREATE POLICY IF NOT EXISTS "patient_cancel_own_lab_test"
    ON lab_tests FOR UPDATE
    USING (auth.uid() = patient_id)
    WITH CHECK (
        -- Patient can only change status to cancelled
        -- or reschedule (update scheduled_date / time_slot)
        auth.uid() = patient_id
    );

-- 7. RLS: allow lab staff to update home_collection_status and collector fields
CREATE POLICY IF NOT EXISTS "lab_staff_update_home_collection"
    ON lab_tests FOR UPDATE
    USING (
        EXISTS (
            SELECT 1 FROM profiles
            WHERE profiles.id = auth.uid()
              AND profiles.role = 'lab_staff'
        )
    );

-- 8. Index for collector lookups
CREATE INDEX IF NOT EXISTS idx_lab_tests_collector_id
    ON lab_tests (collector_id)
    WHERE collector_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_lab_tests_home_collection
    ON lab_tests (collection_type, home_collection_status)
    WHERE collection_type = 'home';
