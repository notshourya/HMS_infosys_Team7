-- Allow admins to update any profile
CREATE POLICY "admins_can_update_profiles" ON profiles
  FOR UPDATE USING (
    EXISTS (
      SELECT 1 FROM user_role_assignments
      WHERE user_id = auth.uid()
        AND role = 'admin'
        AND is_active = true
    )
  );

-- Allow admins to update staff_accounts
CREATE POLICY "admins_can_update_staff_accounts" ON staff_accounts
  FOR UPDATE USING (
    EXISTS (
      SELECT 1 FROM user_role_assignments
      WHERE user_id = auth.uid()
        AND role = 'admin'
        AND is_active = true
    )
  );

-- Allow admins to update doctor_accounts
CREATE POLICY "admins_can_update_doctor_accounts" ON doctor_accounts
  FOR UPDATE USING (
    EXISTS (
      SELECT 1 FROM user_role_assignments
      WHERE user_id = auth.uid()
        AND role = 'admin'
        AND is_active = true
    )
  );

-- Allow admins to update nurse_accounts
CREATE POLICY "admins_can_update_nurse_accounts" ON nurse_accounts
  FOR UPDATE USING (
    EXISTS (
      SELECT 1 FROM user_role_assignments
      WHERE user_id = auth.uid()
        AND role = 'admin'
        AND is_active = true
    )
  );
