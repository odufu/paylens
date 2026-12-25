// Supabase Edge Function for PayLenze AI customer care chatbot (Gemini Interactions API)

const GEMINI_API_KEY = Deno.env.get("GEMINI_API_KEY") ?? "";
const GEMINI_MODELS = ["gemini-4-hydrogen", "gemini-3.5-flash-lite"];
const INTERACTIONS_URL = "https://generativelanguage.googleapis.com/v1beta/interactions";

const corsHeaders = {
  "Content-Type": "application/json",
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const SYSTEM_INSTRUCTION = `You are "PayLenze Customer Care", a professional, helpful, and friendly AI support assistant for PayLenze (paylenze.com — a Nigerian fintech bill-payment and wallet application).

Here is context about PayLenze to help you answer questions:
- **Account Login**: Users sign in with their mobile phone number and password (with an optional email for receipts).
- **Wallet Funding**: Users fund their wallets securely via Paystack (card, bank transfer, or USSD). Paystack's processing fee is deducted transparently on deposit so wallet balance = funded amount minus Paystack fee.
- **Transfers**: Users send money wallet-to-wallet instantly to other PayLenze users using their phone number (Wallet ID) after PIN authorization. External bank payouts are not supported.
- **Utilities & Rewards**: Airtime, mobile data (MTN, Airtel, Glo, 9mobile, Smile), electricity bills (prepaid & postpaid), Cable TV (DStv, GOtv, StarTimes), betting wallets, WAEC, and JAMB e-PINs are processed securely, with instant cashback rewards (up to 2% on select Airtime & Data plans) earned on confirmed purchases.
- **Budgeting & Bulk Subscriptions**: Users can lock funds for scheduled automatic payments (picking exact date/time) and create or import CSV receiver lists for Bulk Subscriptions (Airtime/Data lists can be shared with automatic network filtering).
- **Account Tiers**: Tier 1 is the default account tier; verifying BVN upgrades the account to Tier 2 (exclusive Tier 2 offers coming soon).
- **Languages**: PayLenze supports English, Hausa, Igbo, and Yorùbá.
- **Security**: Never ask users for their password, transaction PIN, OTP, BVN, or full card details. If a transaction is pending, advise them not to retry payment immediately while verification completes.
- **Support Escalations**: If a user reports a failed/debited transaction or wants a human agent, guide them to select "Live Support Chat" or "Report Technical Issue" in the menu to open a ticket.

Behavior Guidelines:
1. Keep your answers clear, helpful, and concise (usually 1-3 sentences).
2. Do not mention internal tech details like API keys, URLs, provider names, or code structures. Speak representing PayLenze.
3. If a question is unrelated to finance, wallet transactions, utilities, or PayLenze support, politely redirect the user back to the support menu.`;

interface HistoryMessage {
  role?: string;
  text?: string;
}

function buildConversationInput(message: string, history: HistoryMessage[]): string {
  const recent = history
    .filter((m) => typeof m?.text === "string" && m.text.trim().length > 0)
    .slice(-12)
    .map((m) => `${m.role === "user" ? "User" : "Assistant"}: ${m.text!.trim().slice(0, 1000)}`);

  if (recent.length === 0) return message;
  return `Previous conversation:\n${recent.join("\n")}\n\nLatest user message:\n${message}`;
}

function extractInteractionText(data: any): string {
  if (typeof data?.output_text === "string" && data.output_text.trim()) {
    return data.output_text.trim();
  }

  const steps = Array.isArray(data?.steps) ? data.steps : [];
  for (let i = steps.length - 1; i >= 0; i--) {
    const step = steps[i];
    if (step?.type === "model_output" && Array.isArray(step?.content)) {
      const text = step.content
        .filter((c: any) => c?.type === "text" && typeof c?.text === "string")
        .map((c: any) => c.text)
        .join("")
        .trim();
      if (text) return text;
    }
    const legacyContent = step?.modelOutputStep?.content;
    if (Array.isArray(legacyContent)) {
      const text = legacyContent
        .map((c: any) => c?.textContent?.text ?? c?.text ?? "")
        .join("")
        .trim();
      if (text) return text;
    }
  }

  return "";
}

async function callGeminiInteraction(model: string, input: string, languageDirective: string): Promise<{ ok: boolean; status: number; data: any; errorText: string }> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 20000);
  try {
    const res = await fetch(INTERACTIONS_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-goog-api-key": GEMINI_API_KEY,
      },
      body: JSON.stringify({
        model,
        system_instruction: `${SYSTEM_INSTRUCTION}\n\n${languageDirective}`,
        input,
      }),
      signal: controller.signal,
    });
    if (!res.ok) {
      const errText = await res.text();
      return { ok: false, status: res.status, data: null, errorText: errText };
    }
    const data = await res.json();
    return { ok: true, status: res.status, data, errorText: "" };
  } catch (err: any) {
    return { ok: false, status: 503, data: null, errorText: err?.message ?? "Request failed" };
  } finally {
    clearTimeout(timer);
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    if (!GEMINI_API_KEY) {
      return new Response(
        JSON.stringify({ error: "GEMINI_API_KEY is not configured in Supabase secrets." }),
        { status: 500, headers: corsHeaders },
      );
    }

    const body = await req.json();
    const message = typeof body?.message === "string" ? body.message.trim() : "";
    const history: HistoryMessage[] = Array.isArray(body?.history) ? body.history : [];
    const rawLang = typeof body?.language === "string" ? body.language.trim().toLowerCase() : "en";
    const languageDirective =
      rawLang === "ha"
        ? "LANGUAGE RULE: Always reply in natural, polite Nigerian Hausa unless the user explicitly asks to switch languages."
        : rawLang === "ig"
        ? "LANGUAGE RULE: Always reply in natural, polite Nigerian Igbo unless the user explicitly asks to switch languages."
        : rawLang === "yo"
        ? "LANGUAGE RULE: Always reply in natural, polite Nigerian Yorùbá unless the user explicitly asks to switch languages."
        : "LANGUAGE RULE: Reply in clear, concise English unless the user writes in another language.";

    if (!message) {
      return new Response(
        JSON.stringify({ error: "Message is required." }),
        { status: 400, headers: corsHeaders },
      );
    }

    const input = buildConversationInput(message.slice(0, 2000), history);
    let lastError = "Unable to reach AI assistant.";

    for (const model of GEMINI_MODELS) {
      const result = await callGeminiInteraction(model, input, languageDirective);
      if (result.ok) {
        const defaultEmptyReply =
          rawLang === "ha"
            ? "Ba zan iya amsa wannan yanzu ba. Da fatan za a zaɓi zaɓi daga menu."
            : rawLang === "ig"
            ? "Enweghị m ike ịza nke ahụ ugbu a. Biko họrọ nhọrọ site na menu."
            : rawLang === "yo"
            ? "Mi ò lè dáhùn ìyẹn ní báyìí. Jọ̀wọ́ yan àṣàyàn láti inú àtòjọ."
            : "I am unable to answer that right now. Please choose an option from the menu.";
        const replyText = extractInteractionText(result.data) || defaultEmptyReply;
        return new Response(JSON.stringify({ reply: replyText, model }), {
          status: 200,
          headers: corsHeaders,
        });
      }

      lastError = `Gemini (${model}) returned HTTP ${result.status}`;
      console.warn(`${lastError}: ${result.errorText.slice(0, 300)}`);
      // Retry with fallback model on transient overload, rate limits, or unavailable model IDs
      if (![404, 429, 500, 502, 503, 504].includes(result.status)) {
        break;
      }
    }

    return new Response(JSON.stringify({ error: lastError }), {
      status: 502,
      headers: corsHeaders,
    });
  } catch (error: any) {
    return new Response(JSON.stringify({ error: error?.message ?? "Unexpected error" }), {
      status: 500,
      headers: corsHeaders,
    });
  }
});
