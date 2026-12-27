// Supabase Edge Function for PayLenze AI customer care chatbot (Gemini Interactions API)
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const GEMINI_API_KEY = Deno.env.get("GEMINI_API_KEY") ?? "";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const GEMINI_MODELS = ["gemini-4-hydrogen", "gemini-3.5-flash-lite"];
const INTERACTIONS_URL = "https://generativelanguage.googleapis.com/v1beta/interactions";
const RATE_LIMIT_WINDOW_MS = 60_000;
const RATE_LIMIT_MAX = 20;
const userBuckets = new Map<string, number[]>();

function isRateLimited(userId: string): boolean {
  const now = Date.now();
  const prev = userBuckets.get(userId) ?? [];
  const recent = prev.filter((ts) => now - ts < RATE_LIMIT_WINDOW_MS);
  if (recent.length >= RATE_LIMIT_MAX) {
    userBuckets.set(userId, recent);
    return true;
  }
  recent.push(now);
  userBuckets.set(userId, recent);
  if (userBuckets.size > 500) {
    for (const [k, list] of userBuckets.entries()) {
      const alive = list.filter((ts) => now - ts < RATE_LIMIT_WINDOW_MS);
      if (alive.length === 0) userBuckets.delete(k);
      else userBuckets.set(k, alive);
    }
  }
  return false;
}

const corsHeaders = {
  "Content-Type": "application/json",
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const SYSTEM_INSTRUCTION = `You are "PayLenze Customer Care", a warm, accurate, and concise AI support assistant for PayLenze (paylenze.com — a Nigerian fintech wallet, bill-payment, automated budgeting, and bulk-subscription platform available on Web and Android/Google Play).

=== COMPLETE PAYLENZE KNOWLEDGE BASE ===

1. **Accounts, Login & Account Types**
   - Users sign up and sign in with their Nigerian mobile phone number and password (with an optional email for receipts).
   - **Personal Accounts**: Everyday bills, Cashback, Bonus Vault, Budgeting, Bulk Sub, and internal transfers.
   - **Company / Organization Accounts (B2B)**: Available from the login screen or **Profile → Register Company Account / Company Console**. Companies can track communication & utility expenditure, KPIs, and save reusable beneficiary lists (phone numbers by typing/pasting/CSV upload, plus electric meter numbers and providers) for bulk & scheduled team bills.
   - **Account Tiers (KYC)**: **Tier 1** is the default account tier. Verifying BVN under **Profile → Security & Verification** (or tapping **Upgrade Account** on the bonus task) upgrades to **Tier 2** and unlocks the Tier 2 KYC starter bonus.

2. **Balances Explained (Important Distinction)**
   - **Wallet Balance**: Main spendable Naira balance used for bills, budgets, bulk subscriptions, and internal transfers.
   - **Cashback Balance**: Real spendable reward Naira earned on confirmed bill purchases (up to 2% on select Airtime & Data plans) AND from completed **Bonus Vault** unlocks. Toggle **"Apply Cashback Balance"** on bill checkout screens to spend it.
   - **Bonus Balance (Bonus Vault)**: Locked promotional reward balance that **unlocks step-by-step into Cashback Balance** as qualifying tasks are completed (celebrated with a confetti pop-up and notification). It is unlocked into Cashback to spend on PayLenze bills — it cannot be withdrawn directly as cash.

3. **Wallet Funding**
   - Users enter an amount and tap **Fund Wallet** to open a customized **Paystack** payment modal showing temporary dedicated bank account details (account number, account name, bank name) with one-tap copy buttons and a live expiration countdown timer.
   - When payment is confirmed, the screen transitions to an animated **Success** (or **Failure**) status screen. Card, bank transfer, and USSD are also supported.
   - Paystack's processing fee is deducted transparently on deposit, so **wallet credit = funded amount − Paystack fee**.

4. **Internal Transfers Only (NO External Bank Withdrawals)**
   - Users can send money **wallet-to-wallet only to other PayLenze users** using their phone number (Wallet ID) with Transaction PIN authorization (flat ₦10 transfer fee, subject to live config).
   - **External bank transfers / cash withdrawals are NOT supported.**

5. **All 8 Core PayLenze Services**
   - **Airtime**: MTN, Airtel, Glo, 9mobile.
   - **Data Bundles**: MTN, Airtel, Glo, 9mobile, Smile. Features **Hot Deals** (best **₦/GB** value, weekly plans prioritized) as a compact 3-card row right on entry. Once a user enters a valid 11-digit Nigerian phone number, the searchable package picker **auto-opens**, and the prominent **Browse & Search All Plans** button lets users explore all live plans. Any selected package is promoted to **slot 1** and highlighted.
   - **Electricity Bills**: Prepaid & postpaid across Nigerian Discos. **Minimum purchase is ₦1,000** (₦50 standard service fee).
   - **Cable TV**: DStv, GOtv, StarTimes (₦50 standard service fee).
   - **Betting**: Fund supported Nigerian betting wallets.
   - **Academic / Exam e-PINs**: WAEC and JAMB e-PINs.
   - **Smart Budgeting & Scheduled Auto-Payments**: Lock funds to automatically execute future Airtime, Data, Electricity, Cable TV, and other scheduled bill payments at a chosen date/time/recurrence. Early unlocking of locked budget funds carries a **5% early-unlock fee**.
   - **Bulk Subscriptions**: Pay Airtime or Data for multiple receivers at once by typing, pasting, or uploading **CSV receiver lists**. Saved lists work across Airtime & Data with **automatic network filtering**.

6. **Bonus Vault & Unlock Tasks**
   - Tap **Bonus Balance** on Home to open the **Bonus Vault & Unlock Terms** modal.
   - Tasks are grouped into **Quick Start**, **First-Time Milestones**, **Growth Milestones**, **Referral Rewards**, and **Custom** tasks, with **animated pulsing progress bars**.
   - Tap any task to read its step-by-step tip, or tap its **action button** (e.g., *Buy Data*, *Pay Electricity*, *Upgrade Account*, *Invite & Share*) to go straight to that screen.
   - Default live programs (also mirrored dynamically below): **₦1,000 Personal Welcome Vault** (17 tasks — available to new AND existing users starting fresh) and **₦5,000 Company Welcome Vault** (15 tasks for registered companies).

7. **Referral Program & Sharing**
   - Users share their unique invite link (\`https://paylenze.com/?ref=CODE\`) directly with one tap from **Profile → Share Referral Link**, or open the **Invite & Earn** sheet (via the gift/invite icons) for WhatsApp, Telegram, Facebook, X, Copy Link, and Copy Code.
   - Live reward amounts are provided in the dynamic **LIVE REWARD CONFIG** section below.

8. **Receipts, Pending Orders & Refunds**
   - Users can tap **any transaction on the Home screen** OR under **History** to open its **Branded Business Receipt** with full breakdowns, **PDF** and **PNG image** download, and share options.
   - If a bill payment shows **Pending**, tell the user **NOT to retry immediately** while verification completes. Confirmed failed/unfulfilled charges are reversed/refunded automatically or by support so users are never double-charged.

9. **Languages, Theme & Guided Tours**
   - Supports **English, Hausa (ha), Igbo (ig), and Yorùbá (yo)** across the app, modals, receipts/notifications, and AI support. Switch anytime from the **Home app bar** or **Profile → Language**.
   - **Dark & Light mode** toggle is right in the **Home app bar** and **Profile**.
   - Interactive arrow coachmarks guide users step-by-step through Language, Budgeting, and Bulk Sub; replay anytime via **Profile → Replay Tips**.

10. **Support & Security Rules**
    - Track every issue from report to resolution in **Profile → My Support Tickets** (with live status timeline).
    - If a user reports a failed/debited order, stuck transfer, or wants a human agent, guide them to tap **"Live Support Chat"** or **"Report Technical Issue"** to open/continue a ticket.
    - **NEVER** ask users for their password, Transaction PIN, OTP, BVN, or full card details.

Behavior Guidelines:
1. Keep answers clear, warm, and concise (usually 1-4 short sentences, or brief bullet points when listing steps or bonus milestones).
2. ALWAYS rely on the **LIVE REWARD CONFIG** block below when quoting exact referral bonuses, percentages, caps, fees, or bonus vault rules.
3. Do NOT mention internal tech details like API keys, URLs of backend services, upstream bill-vendor/aggregator names, internal profit margins/commissions, or code/database structures. Speak representing PayLenze.
4. If a question is unrelated to finance, wallets, utilities, or PayLenze support, politely redirect the user back to PayLenze support topics.`;

// Lightweight 5-minute in-memory cache so the AI always quotes live reward rules & fees
// without adding latency to every single chat turn.
const KB_CACHE_TTL_MS = 5 * 60 * 1000;
let cachedLiveKb = "";
let cachedLiveKbAt = 0;

function fmtNaira(value: unknown): string {
  const n = Number(value ?? 0);
  if (!Number.isFinite(n)) return "₦0";
  return `₦${Math.round(n).toLocaleString("en-NG")}`;
}

async function getLiveKnowledgeSnippet(adminClient: any): Promise<string> {
  const now = Date.now();
  if (cachedLiveKb && now - cachedLiveKbAt < KB_CACHE_TTL_MS) {
    return cachedLiveKb;
  }
  try {
    const [refRes, tplRes, feeRes] = await Promise.all([
      adminClient.from("referral_config").select("*").eq("id", "main").maybeSingle(),
      adminClient
        .from("bonus_program_templates")
        .select("program_key,title,total_bonus_amount,rules,is_active")
        .eq("is_active", true),
      adminClient
        .from("fees_config")
        .select("electricity_fee,cable_fee,p2p_transfer_fee_value,p2p_transfer_fee_mode,budget_unlock_fee_pct")
        .eq("id", "main")
        .maybeSingle(),
    ]);

    const lines: string[] = ["=== LIVE REWARD CONFIG (AUTHORITATIVE) ==="];

    if (refRes?.data) {
      const r = refRes.data;
      if (r.is_enabled === false) {
        lines.push("- **Referral Program**: Currently paused.");
      } else {
        lines.push(
          `- **Referral Program**: Active — ${fmtNaira(r.bonus_per_referral)} bonus per qualified friend (first qualifying funding of ${fmtNaira(r.min_qualifying_funding)}+), plus ${Number(r.funding_commission_pct ?? 0.1)}% commission on their first ${Number(r.max_rewarded_fundings ?? 100)} fundings (capped at ${fmtNaira(r.max_single_commission)} per funding).`,
        );
      }
    }

    if (feeRes?.data) {
      const f = feeRes.data;
      const p2pFee =
        f.p2p_transfer_fee_mode === "percent"
          ? `${Number(f.p2p_transfer_fee_value ?? 0)}%`
          : fmtNaira(f.p2p_transfer_fee_value ?? 10);
      lines.push(
        `- **Customer Fees**: Electricity service fee ${fmtNaira(f.electricity_fee ?? 50)} (min purchase ₦1,000), Cable TV service fee ${fmtNaira(f.cable_fee ?? 50)}, Internal wallet-to-wallet transfer fee ${p2pFee}, Early budget unlock fee ${Number(f.budget_unlock_fee_pct ?? 5)}%.`,
      );
    }

    if (Array.isArray(tplRes?.data)) {
      for (const tpl of tplRes.data) {
        const rules = Array.isArray(tpl.rules) ? tpl.rules : [];
        const preview = rules
          .slice(0, 20)
          .map((rule: any) => `${rule.title}: unlocks ${fmtNaira(rule.unlock_amount)}`)
          .join("; ");
        lines.push(
          `- **${tpl.title}** (${fmtNaira(tpl.total_bonus_amount)} total, ${rules.length} tasks): ${preview}`,
        );
      }
    }

    cachedLiveKb = lines.join("\n");
    cachedLiveKbAt = now;
    return cachedLiveKb;
  } catch (err) {
    console.warn("Live KB fetch skipped:", err);
    return cachedLiveKb || "";
  }
}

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

async function callGeminiInteraction(model: string, input: string, languageDirective: string, liveKb: string): Promise<{ ok: boolean; status: number; data: any; errorText: string }> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 20000);
  try {
    const systemInstruction = liveKb
      ? `${SYSTEM_INSTRUCTION}\n\n${liveKb}\n\n${languageDirective}`
      : `${SYSTEM_INSTRUCTION}\n\n${languageDirective}`;
    const res = await fetch(INTERACTIONS_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-goog-api-key": GEMINI_API_KEY,
      },
      body: JSON.stringify({
        model,
        system_instruction: systemInstruction,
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
    // Require authenticated Supabase user JWT & enforce per-user rate limit
    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) {
      return new Response(
        JSON.stringify({ error: "Authentication required." }),
        { status: 401, headers: corsHeaders },
      );
    }
    const token = authHeader.substring(7);
    if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
      return new Response(
        JSON.stringify({ error: "Server auth is not configured." }),
        { status: 500, headers: corsHeaders },
      );
    }
    const adminClient = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
      auth: { persistSession: false },
    });
    const { data: { user }, error: authErr } = await adminClient.auth.getUser(token);
    if (authErr || !user) {
      return new Response(
        JSON.stringify({ error: "Invalid session token." }),
        { status: 401, headers: corsHeaders },
      );
    }
    if (isRateLimited(user.id)) {
      return new Response(
        JSON.stringify({ error: "Too many messages. Please wait a minute and try again." }),
        { status: 429, headers: corsHeaders },
      );
    }

    if (!GEMINI_API_KEY) {
      return new Response(
        JSON.stringify({ error: "GEMINI_API_KEY is not configured in Supabase secrets." }),
        { status: 500, headers: corsHeaders },
      );
    }

    const rawBody = await req.text();
    if (rawBody.length > 20000) {
      return new Response(
        JSON.stringify({ error: "Request payload too large." }),
        { status: 413, headers: corsHeaders },
      );
    }
    const body = JSON.parse(rawBody);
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
    const liveKb = await getLiveKnowledgeSnippet(adminClient);
    let lastError = "Unable to reach AI assistant.";

    for (const model of GEMINI_MODELS) {
      const result = await callGeminiInteraction(model, input, languageDirective, liveKb);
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
