-- Staff OTP table for 2FA email verification
CREATE TABLE staff_otp (
  session_token  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  auth_id        UUID NOT NULL,
  otp_hash       TEXT NOT NULL,
  response_payload JSONB NOT NULL,
  expires_at     TIMESTAMPTZ NOT NULL,
  used           BOOLEAN DEFAULT false,
  created_at     TIMESTAMPTZ DEFAULT now()
);

CREATE INDEX ON staff_otp (auth_id);
CREATE INDEX ON staff_otp (expires_at);

-- Only service role can access — no RLS needed for public access
ALTER TABLE staff_otp ENABLE ROW LEVEL SECURITY;
