import { SmtpClient } from "https://deno.land/x/smtp@v0.7.0/mod.ts";

const OTP_HTML = (fullName: string, otp: string) => `<!DOCTYPE html>
<html>
<head><meta charset="UTF-8"/></head>
<body style="margin:0;padding:0;background:#f0f4f8;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif;">
  <table width="100%" cellpadding="0" cellspacing="0" style="background:#f0f4f8;padding:40px 0;">
    <tr>
      <td align="center">
        <table width="520" cellpadding="0" cellspacing="0" style="background:#fff;border-radius:16px;overflow:hidden;box-shadow:0 4px 24px rgba(0,0,0,0.08);">
          <tr>
            <td style="background:linear-gradient(135deg,#1a56db,#0e3fa8);padding:32px 40px;text-align:center;">
              <div style="font-size:26px;font-weight:700;color:#fff;">🏥 HMS Team7</div>
              <div style="font-size:12px;color:rgba(255,255,255,0.7);margin-top:4px;letter-spacing:1px;text-transform:uppercase;">Security Verification</div>
            </td>
          </tr>
          <tr>
            <td style="padding:40px;text-align:center;">
              <p style="font-size:20px;font-weight:600;color:#111827;margin:0 0 8px;">Your login verification code</p>
              <p style="font-size:14px;color:#6b7280;margin:0 0 32px;">Hi ${fullName}, use the code below to complete your sign-in. It expires in <strong>5 minutes</strong>.</p>
              <div style="display:inline-block;background:#f0f4f8;border:2px dashed #c7d2fe;border-radius:14px;padding:24px 48px;margin-bottom:32px;">
                <span style="font-size:44px;font-weight:700;color:#1a56db;letter-spacing:12px;font-family:'Courier New',monospace;">${otp}</span>
              </div>
              <table width="100%" cellpadding="0" cellspacing="0">
                <tr>
                  <td style="background:#fff7ed;border:1px solid #fed7aa;border-radius:10px;padding:16px 20px;">
                    <p style="margin:0;font-size:13px;color:#92400e;line-height:1.5;">
                      ⚠️ <strong>Never share this code</strong> with anyone, including HMS staff or admins. This code is single-use only.
                    </p>
                  </td>
                </tr>
              </table>
              <p style="font-size:12px;color:#9ca3af;margin:24px 0 0;">
                If you didn't attempt to log in, contact your administrator immediately.
              </p>
            </td>
          </tr>
          <tr>
            <td style="background:#f9fafb;border-top:1px solid #f3f4f6;padding:16px 40px;text-align:center;">
              <p style="margin:0;font-size:12px;color:#d1d5db;">HMS Team7 · Confidential · Do not forward</p>
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>`;

export async function sendOTPEmail(
  to: string,
  fullName: string,
  otp: string
): Promise<void> {
  const user = Deno.env.get("GMAIL_USER");
  const pass = Deno.env.get("GMAIL_APP_PASSWORD");
  if (!user || !pass) throw new Error("GMAIL_USER or GMAIL_APP_PASSWORD not set");

  const client = new SmtpClient();

  // Port 465 = SMTPS (TLS from the start) — more reliable than 587 STARTTLS in Deno
  await client.connectTLS({
    hostname: "smtp.gmail.com",
    port: 465,
    username: user,
    password: pass,
  });

  await client.send({
    from: user,
    to,
    subject: `${otp} is your HMS login code`,
    content: OTP_HTML(fullName, otp),
    html: OTP_HTML(fullName, otp),
  });

  await client.close();
}

export async function hashOTP(otp: string): Promise<string> {
  const data = new TextEncoder().encode(otp);
  const hashBuffer = await crypto.subtle.digest("SHA-256", data);
  return Array.from(new Uint8Array(hashBuffer))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}
