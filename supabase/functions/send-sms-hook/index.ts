import { Webhook } from "https://esm.sh/standardwebhooks@1.0.0";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { sendSmsMessage, type SmsProviderChoice } from "../_shared/sms_sender.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const HOOK_SECRET_RAW = (Deno.env.get("SEND_SMS_HOOK_SECRET") ?? "").trim();

function verifyHook(payload: string, headers: Record<string, string>) {
  const candidates = HOOK_SECRET_RAW.split("|")
    .map((s) => s.trim().replace(/^v1,whsec_/, ""))
    .filter((s) => s.length > 0);
  if (candidates.length === 0) {
    throw new Error("SEND_SMS_HOOK_SECRET is not configured");
  }
  let lastError: unknown;
  for (const secret of candidates) {
    try {
      const wh = new Webhook(secret);
      return wh.verify(payload, headers) as {
        user?: { phone?: string };
        sms?: { otp?: string };
      };
    } catch (err) {
      lastError = err;
    }
  }
  throw lastError ?? new Error("Invalid webhook signature");
}

function normalizePhone(raw: string): string {
  const digits = raw.replace(/\D/g, "");
  if (!digits) return "";
  if (digits.startsWith("234") && digits.length === 13) return `+${digits}`;
  if (digits.startsWith("0") && digits.length === 11) return `+234${digits.slice(1)}`;
  return `+${digits}`;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return new Response("Method not allowed", { status: 405 });
  }

  try {
    const payload = await req.text();
    const headers = Object.fromEntries(req.headers.entries());
    const { user, sms } = verifyHook(payload, headers);

    const phone = normalizePhone(user?.phone ?? "");
    const otp = (sms?.otp ?? "").trim();
    if (!phone || !/^\+[1-9][0-9]{9,14}$/.test(phone) || !/^[0-9]{4,8}$/.test(otp)) {
      return new Response(
        JSON.stringify({ error: { http_code: 400, message: "Invalid hook payload" } }),
        { status: 400, headers: { "Content-Type": "application/json" } },
      );
    }

    const admin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
    const { data: reservation, error: reserveErr } = await admin.rpc(
      "check_and_reserve_sms_send",
      {
        p_phone: phone,
        p_ip: req.headers.get("cf-connecting-ip") ??
          req.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ??
          "auth-hook",
        p_purpose: "auth_hook",
      },
    );

    if (reserveErr || !reservation?.allowed) {
      return new Response(
        JSON.stringify({
          error: {
            http_code: 429,
            message: reservation?.message ?? "SMS rate limit exceeded",
          },
        }),
        { status: 429, headers: { "Content-Type": "application/json" } },
      );
    }

    const logId = reservation.log_id as string;
    const preferred = (reservation.sms_provider ?? "auto") as SmsProviderChoice;
    const sendRes = await sendSmsMessage(
      phone,
      `Your PayLenze verification code is ${otp}. Do not share this code with anyone.`,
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
      return new Response(
        JSON.stringify({
          error: {
            http_code: sendRes.notConfigured ? 503 : 502,
            message: sendRes.error ?? "SMS delivery failed",
          },
        }),
        {
          status: sendRes.notConfigured ? 503 : 502,
          headers: { "Content-Type": "application/json" },
        },
      );
    }

    return new Response(JSON.stringify({}), {
      status: 200,
      headers: { "Content-Type": "application/json" },
    });
  } catch (err) {
    return new Response(
      JSON.stringify({
        error: {
          http_code: 401,
          message: err instanceof Error ? err.message : "Unauthorized hook call",
        },
      }),
      { status: 401, headers: { "Content-Type": "application/json" } },
    );
  }
});
