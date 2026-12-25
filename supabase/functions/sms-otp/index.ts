import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  resolveConfiguredSmsProvider,
  sendSmsMessage,
  type SmsProviderChoice,
} from "../_shared/sms_sender.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Content-Type": "application/json",
};

function json(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: CORS_HEADERS });
}

function getClientIp(req: Request): string {
  const cf = req.headers.get("cf-connecting-ip")?.trim();
  if (cf) return cf.slice(0, 64);
  const xff = req.headers.get("x-forwarded-for")?.split(",")[0]?.trim();
  if (xff) return xff.slice(0, 64);
  const realIp = req.headers.get("x-real-ip")?.trim();
  if (realIp) return realIp.slice(0, 64);
  return "unknown";
}

function normalizePhone(raw: unknown): string {
  if (typeof raw !== "string") return "";
  const digits = raw.replace(/\D/g, "");
  if (!digits) return "";
  if (digits.startsWith("234") && digits.length === 13) return `+${digits}`;
  if (digits.startsWith("0") && digits.length === 11) return `+234${digits.slice(1)}`;
  if (digits.length >= 10 && digits.length <= 15) return `+${digits}`;
  return "";
}

function isValidE164(phone: string): boolean {
  return /^\+[1-9][0-9]{9,14}$/.test(phone);
}

/** Rejection-sampled CSPRNG 6-digit OTP (no modulo bias). */
function generateOtp6(): string {
  const buf = new Uint32Array(1);
  const limit = 4294000000; // multiple of 1,000,000
  while (true) {
    crypto.getRandomValues(buf);
    if (buf[0] < limit) {
      return String(buf[0] % 1000000).padStart(6, "0");
    }
  }
}

function generateResetToken(): string {
  const bytes = new Uint8Array(32);
  crypto.getRandomValues(bytes);
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}

async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(value),
  );
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

function validateNewPassword(pwd: unknown): string | null {
  if (typeof pwd !== "string" || pwd.length < 8) {
    return "Password must be at least 8 characters.";
  }
  if (!/[A-Za-z]/.test(pwd) || !/[0-9]/.test(pwd)) {
    return "Password must contain at least one letter and one number.";
  }
  if (pwd.length > 128) {
    return "Password is too long.";
  }
  return null;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") {
    return json({ error: "Method not allowed" }, 405);
  }

  try {
    const admin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
    const body = await req.json().catch(() => ({}));
    const action = typeof body?.action === "string" ? body.action.trim() : "";
    const clientIp = getClientIp(req);

    // Helper: authenticate caller JWT for logged-in actions
    const requireAuthUser = async () => {
      const authHeader = req.headers.get("Authorization") ?? "";
      if (!authHeader.startsWith("Bearer ")) return null;
      const token = authHeader.slice(7).trim();
      if (!token) return null;
      const { data: { user }, error } = await admin.auth.getUser(token);
      if (error || !user) return null;
      return user;
    };

    // Helper: read current sms_otp_config provider preference
    const getPreferredProvider = async (): Promise<SmsProviderChoice> => {
      const { data } = await admin
        .from("sms_otp_config")
        .select("sms_provider")
        .eq("id", 1)
        .maybeSingle();
      const val = String(data?.sms_provider ?? "auto");
      return (val === "termii" || val === "twilio" ? val : "auto");
    };

    // ------------------------------------------------------------------
    // 1. Send phone verification OTP (authenticated user only)
    // ------------------------------------------------------------------
    if (action === "send_phone_verify_otp") {
      const user = await requireAuthUser();
      if (!user) return json({ error: "Authentication required." }, 401);

      const { data: profile } = await admin
        .from("profiles")
        .select("phone, phone_verified")
        .eq("id", user.id)
        .maybeSingle();

      if (profile?.phone_verified === true) {
        return json({
          already_verified: true,
          message: "Your phone number is already verified.",
        });
      }

      const phone = normalizePhone(profile?.phone || user.phone || "");
      if (!isValidE164(phone)) {
        return json({ error: "No valid phone number is linked to your account." }, 400);
      }

      // Check SMS provider config BEFORE burning user cooldown / hourly cap
      const preferred = await getPreferredProvider();
      if (!resolveConfiguredSmsProvider(preferred)) {
        return json(
          {
            error:
              "SMS verification is not active yet. Please add TERMII_API_KEY (recommended for Nigeria) or Twilio secrets in Supabase Edge Function Secrets.",
            not_configured: true,
          },
          503,
        );
      }

      const { data: reservation, error: reserveErr } = await admin.rpc(
        "check_and_reserve_sms_send",
        { p_phone: phone, p_ip: clientIp, p_purpose: "phone_verify" },
      );
      if (reserveErr) {
        return json({ error: "Unable to process SMS request right now." }, 500);
      }
      if (!reservation?.allowed) {
        return json(
          {
            error: reservation?.message ?? "Rate limit exceeded. Please wait.",
            reason: reservation?.reason,
            retry_after_seconds: reservation?.retry_after_seconds,
          },
          429,
        );
      }

      const logId = reservation.log_id as string;
      const expiryMins = Number(reservation.otp_expiry_minutes ?? 10);
      const otp = generateOtp6();

      const { error: storeErr } = await admin.rpc("store_sms_otp_hash", {
        p_user_id: user.id,
        p_phone: phone,
        p_purpose: "phone_verify",
        p_code: otp,
        p_expiry_minutes: expiryMins,
      });
      if (storeErr) {
        await admin.rpc("finalize_sms_send_log", {
          p_log_id: logId,
          p_status: "failed",
          p_provider: "none",
          p_error: storeErr.message,
        });
        return json({ error: "Could not generate verification code." }, 500);
      }

      const sendRes = await sendSmsMessage(
        phone,
        `Your PayLenze verification code is ${otp}. Expires in ${expiryMins} min. Do not share this code.`,
        preferred,
      );

      await admin.rpc("finalize_sms_send_log", {
        p_log_id: logId,
        p_status: sendRes.ok ? "sent" : "failed",
        p_provider: sendRes.provider,
        p_message_id: sendRes.messageId ?? null,
        p_error: sendRes.error ?? null,
      });

      if (!sendRes.ok) {
        return json(
          { error: sendRes.error ?? "Failed to send SMS. Please try again later." },
          sendRes.notConfigured ? 503 : 502,
        );
      }

      return json({
        sent: true,
        retry_after_seconds: reservation.cooldown_seconds ?? 60,
        expiry_minutes: expiryMins,
        message: "Verification code sent via SMS.",
      });
    }

    // ------------------------------------------------------------------
    // 2. Verify phone verification OTP (authenticated user only)
    // ------------------------------------------------------------------
    if (action === "verify_phone_otp") {
      const user = await requireAuthUser();
      if (!user) return json({ error: "Authentication required." }, 401);

      const code = typeof body?.code === "string" ? body.code.trim() : "";
      if (!/^[0-9]{6}$/.test(code)) {
        return json({ error: "Enter the 6-digit verification code." }, 400);
      }

      const { data: profile } = await admin
        .from("profiles")
        .select("phone")
        .eq("id", user.id)
        .maybeSingle();

      const phone = normalizePhone(profile?.phone || user.phone || "");
      if (!isValidE164(phone)) {
        return json({ error: "No valid phone number is linked to your account." }, 400);
      }

      const { data: res, error } = await admin.rpc("verify_sms_otp_code", {
        p_phone: phone,
        p_purpose: "phone_verify",
        p_code: code,
      });
      if (error || !res?.valid) {
        return json(
          {
            verified: false,
            error: res?.error ?? "Invalid verification code.",
            attempts_remaining: res?.attempts_remaining,
            locked: res?.locked === true,
          },
          400,
        );
      }

      return json({ verified: true, message: "Phone number verified successfully." });
    }

    // ------------------------------------------------------------------
    // 3. Send password reset OTP (public, anti-enumeration + rate-limited)
    // ------------------------------------------------------------------
    if (action === "send_password_reset_otp") {
      const phone = normalizePhone(body?.phone);
      if (!isValidE164(phone)) {
        return json({ error: "Please enter a valid mobile phone number." }, 400);
      }

      const preferred = await getPreferredProvider();
      if (!resolveConfiguredSmsProvider(preferred)) {
        return json(
          {
            error:
              "Password reset via SMS is not active yet because no SMS provider API key is configured. Please contact support or configure TERMII_API_KEY.",
            not_configured: true,
          },
          503,
        );
      }

      // Reserve rate-limit slot BEFORE checking existence (prevents probing)
      const { data: reservation, error: reserveErr } = await admin.rpc(
        "check_and_reserve_sms_send",
        { p_phone: phone, p_ip: clientIp, p_purpose: "password_reset" },
      );
      if (reserveErr) {
        return json({ error: "Unable to process request right now." }, 500);
      }
      if (!reservation?.allowed) {
        return json(
          {
            error: reservation?.message ?? "Too many requests. Please try again later.",
            reason: reservation?.reason,
            retry_after_seconds: reservation?.retry_after_seconds,
          },
          429,
        );
      }

      const logId = reservation.log_id as string;
      const expiryMins = Number(reservation.otp_expiry_minutes ?? 10);
      const genericMsg =
        "If an account exists for this phone number, a 6-digit reset code has been sent.";

      const { data: profile } = await admin
        .from("profiles")
        .select("id")
        .eq("phone", phone)
        .maybeSingle();

      // Suppress SMS for unknown phone numbers (saves SMS spend & hides account existence)
      if (!profile?.id) {
        await admin.rpc("finalize_sms_send_log", {
          p_log_id: logId,
          p_status: "suppressed",
          p_provider: "none",
          p_error: "account_not_found",
        });
        return json({
          sent: true,
          retry_after_seconds: reservation.cooldown_seconds ?? 60,
          expiry_minutes: expiryMins,
          message: genericMsg,
        });
      }

      const otp = generateOtp6();
      const { error: storeErr } = await admin.rpc("store_sms_otp_hash", {
        p_user_id: profile.id,
        p_phone: phone,
        p_purpose: "password_reset",
        p_code: otp,
        p_expiry_minutes: expiryMins,
      });
      if (storeErr) {
        await admin.rpc("finalize_sms_send_log", {
          p_log_id: logId,
          p_status: "failed",
          p_provider: "none",
          p_error: storeErr.message,
        });
        return json({ error: "Unable to create reset code right now." }, 500);
      }

      const sendRes = await sendSmsMessage(
        phone,
        `Your PayLenze password reset code is ${otp}. Expires in ${expiryMins} min. Ignore if you did not request this.`,
        preferred,
      );

      await admin.rpc("finalize_sms_send_log", {
        p_log_id: logId,
        p_status: sendRes.ok ? "sent" : "failed",
        p_provider: sendRes.provider,
        p_message_id: sendRes.messageId ?? null,
        p_error: sendRes.error ?? null,
      });

      if (!sendRes.ok) {
        return json(
          { error: "Unable to send SMS code right now. Please try again later." },
          sendRes.notConfigured ? 503 : 502,
        );
      }

      return json({
        sent: true,
        retry_after_seconds: reservation.cooldown_seconds ?? 60,
        expiry_minutes: expiryMins,
        message: genericMsg,
      });
    }

    // ------------------------------------------------------------------
    // 4. Verify password reset OTP → returns short-lived single-use token
    // ------------------------------------------------------------------
    if (action === "verify_password_reset_otp") {
      const phone = normalizePhone(body?.phone);
      const code = typeof body?.code === "string" ? body.code.trim() : "";
      if (!isValidE164(phone) || !/^[0-9]{6}$/.test(code)) {
        return json({ error: "Enter a valid phone number and 6-digit code." }, 400);
      }

      const resetToken = generateResetToken();
      const resetTokenHash = await sha256Hex(resetToken);

      const { data: res, error } = await admin.rpc("verify_sms_otp_code", {
        p_phone: phone,
        p_purpose: "password_reset",
        p_code: code,
        p_reset_token_hash: resetTokenHash,
      });
      if (error || !res?.valid) {
        return json(
          {
            verified: false,
            error: res?.error ?? "Invalid verification code.",
            attempts_remaining: res?.attempts_remaining,
            locked: res?.locked === true,
          },
          400,
        );
      }

      return json({
        verified: true,
        reset_token: resetToken,
        message: "Code verified. You can now set a new password.",
      });
    }

    // ------------------------------------------------------------------
    // 5. Complete password reset (consumes single-use token atomically)
    // ------------------------------------------------------------------
    if (action === "complete_password_reset") {
      const phone = normalizePhone(body?.phone);
      const resetToken = typeof body?.reset_token === "string" ? body.reset_token.trim() : "";
      const newPassword = body?.new_password;

      if (!isValidE164(phone) || !/^[0-9a-f]{64}$/.test(resetToken)) {
        return json({ error: "Invalid reset session. Please restart." }, 400);
      }

      const pwdError = validateNewPassword(newPassword);
      if (pwdError) {
        return json({ error: pwdError }, 400);
      }

      const resetTokenHash = await sha256Hex(resetToken);
      const { data: userId, error: consumeErr } = await admin.rpc(
        "consume_password_reset_token",
        { p_phone: phone, p_reset_token_hash: resetTokenHash },
      );

      if (consumeErr || !userId) {
        return json(
          { error: "Reset session expired or already used. Please request a new code." },
          400,
        );
      }

      const { error: updateErr } = await admin.auth.admin.updateUserById(
        userId as string,
        { password: newPassword as string },
      );
      if (updateErr) {
        return json({ error: "Failed to update password. Please try again." }, 500);
      }

      // Possession of SMS OTP confirms phone ownership
      await admin
        .from("profiles")
        .update({ phone_verified: true, phone_verified_at: new Date().toISOString() })
        .eq("id", userId as string);

      // In-app security alert (best-effort)
      await admin.from("notifications").insert({
        profile_id: userId as string,
        title: "Password Reset Successful",
        body: "Your PayLenze password was reset using SMS verification. If you did not do this, contact support immediately.",
        category: "security",
        is_read: false,
      });

      return json({
        reset: true,
        message: "Password updated successfully. You can now log in.",
      });
    }

    return json({ error: "Unsupported action." }, 400);
  } catch (err) {
    return json(
      { error: err instanceof Error ? err.message : "Unexpected server error." },
      500,
    );
  }
});
