-- Sample bed seed data for the nurse beds flow.
-- Run this in your Supabase SQL editor after confirming the enum values in `bed_status`.

insert into public.beds (
  bed_number,
  ward,
  room,
  status,
  current_patient_id,
  assigned_nurse_id,
  notes
)
values
  ('A-101', 'Ward A', '101', 'available', null, null, 'General ward bed'),
  ('A-102', 'Ward A', '101', 'cleaning', null, null, 'Fresh linen pending'),
  ('A-103', 'Ward A', '102', 'available', null, null, 'Near nursing station'),
  ('B-201', 'Ward B', '201', 'occupied', null, null, 'Reserved for post-op observation'),
  ('B-202', 'Ward B', '201', 'available', null, null, 'Window-side bed'),
  ('C-301', 'Ward C', '301', 'cleaning', null, null, 'Deep cleaning in progress'),
  ('C-302', 'Ward C', '301', 'available', null, null, 'Pediatric bed'),
  ('ICU-01', 'ICU', '1', 'occupied', null, null, 'Critical care bed'),
  ('ICU-02', 'ICU', '1', 'available', null, null, 'Monitored bed'),
  ('ER-07', 'Emergency', '7', 'available', null, null, 'Short-stay emergency bed');
