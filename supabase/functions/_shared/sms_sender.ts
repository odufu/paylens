export type SmsProviderChoice = "auto" | "termii" | "twilio";

export interface SmsSendResult {
  ok: boolean;
  provider: string;
  messageId?: string;
  error?: string;
  notConfigured?: boolean;
}

function getTermiiConfig() {
  const apiKey = (Deno.env.get("TERMII_API_KEY") ?? "").trim();
  const senderId = (Deno.env.get("TERMII_SENDER_ID") ?? "N-Alert").trim();
  const channel = (Deno.env.get("TERMII_CHANNEL") ?? "dnd").trim();
  const baseUrl = (Deno.env.get("TERMII_BASE_URL") ?? "https://api.ng.termii.com")
    .trim()
    .replace(/\/+$/, "");
  return { apiKey, senderId, channel, baseUrl, configured: apiKey.length > 0 };
}

function getTwilioConfig() {
  const accountSid = (Deno.env.get("TWILIO_ACCOUNT_SID") ?? "").trim();
  const authToken = (Deno.env.get("TWILIO_AUTH_TOKEN") ?? "").trim();
  const fromNumber = (Deno.env.get("TWILIO_FROM_NUMBER") ?? "").trim();
  const configured =
    accountSid.length > 0 && authToken.length > 0 && fromNumber.length > 0;
  return { accountSid, authToken, fromNumber, configured };
}

export function resolveConfiguredSmsProvider(
  preferred: SmsProviderChoice = "auto",
): "termii" | "twilio" | null {
  const termii = getTermiiConfig();
  const twilio = getTwilioConfig();
  const envOverride = (Deno.env.get("SMS_PROVIDER") ?? "").trim().toLowerCase();
  const choice =
    preferred !== "auto"
      ? preferred
      : envOverride === "termii" || envOverride === "twilio"
      ? envOverride
      : "auto";

  if (choice === "termii") return termii.configured ? "termii" : null;
  if (choice === "twilio") return twilio.configured ? "twilio" : null;
  if (termii.configured) return "termii";
  if (twilio.configured) return "twilio";
  return null;
}

export async function sendSmsMessage(
  phoneE164: string,
  message: string,
  preferred: SmsProviderChoice = "auto",
): Promise<SmsSendResult> {
  const provider = resolveConfiguredSmsProvider(preferred);
  if (!provider) {
    return {
      ok: false,
      provider: "none",
      notConfigured: true,
      error:
        "SMS service is not configured yet. Add TERMII_API_KEY (recommended for Nigeria) or Twilio secrets in Supabase Edge Function Secrets.",
    };
  }

  if (provider === "termii") {
    const cfg = getTermiiConfig();
    const toDigits = phoneE164.replace(/\D/g, "");
    try {
      const resp = await fetch(`${cfg.baseUrl}/api/sms/send`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          to: toDigits,
          from: cfg.senderId,
          sms: message,
          type: "plain",
          channel: cfg.channel,
          api_key: cfg.apiKey,
        }),
      });
      const data = await resp.json().catch(() => ({}));
      if (!resp.ok || (!data?.message_id && data?.code !== "ok")) {
        return {
          ok: false,
          provider: "termii",
          error:
            typeof data?.message === "string"
              ? data.message
              : `Termii HTTP ${resp.status}`,
        };
      }
      return {
        ok: true,
        provider: "termii",
        messageId: String(data.message_id ?? ""),
      };
    } catch (err) {
      return {
        ok: false,
        provider: "termii",
        error: err instanceof Error ? err.message : "Termii request failed",
      };
    }
  }

  // Twilio fallback
  const cfg = getTwilioConfig();
  try {
    const url = `https://api.twilio.com/2010-04-01/Accounts/${cfg.accountSid}/Messages.json`;
    const auth = btoa(`${cfg.accountSid}:${cfg.authToken}`);
    const body = new URLSearchParams({
      To: phoneE164,
      From: cfg.fromNumber,
      Body: message,
    });
    const resp = await fetch(url, {
      method: "POST",
      headers: {
        "Content-Type": "application/x-www-form-urlencoded",
        Authorization: `Basic ${auth}`,
      },
      body,
    });
    const data = await resp.json().catch(() => ({}));
    if (!resp.ok || !data?.sid) {
      return {
        ok: false,
        provider: "twilio",
        error:
          typeof data?.message === "string"
            ? data.message
            : `Twilio HTTP ${resp.status}`,
      };
    }
    return {
      ok: true,
      provider: "twilio",
      messageId: String(data.sid),
    };
  } catch (err) {
    return {
      ok: false,
      provider: "twilio",
      error: err instanceof Error ? err.message : "Twilio request failed",
    };
  }
}
