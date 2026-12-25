import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-cron-secret",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

function jsonResp(payload: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(payload), { status, headers: corsHeaders });
}

function constantTimeEquals(a: string, b: string): boolean {
  if (!a || !b || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

function generateRequestId(prefix = ""): string {
  const lagos = new Date(Date.now() + 3600 * 1000);
  const yyyy = lagos.getUTCFullYear();
  const mm = String(lagos.getUTCMonth() + 1).padStart(2, "0");
  const dd = String(lagos.getUTCDate()).padStart(2, "0");
  const hh = String(lagos.getUTCHours()).padStart(2, "0");
  const ii = String(lagos.getUTCMinutes()).padStart(2, "0");
  const rand = Math.floor(Math.random() * 900000 + 100000);
  const tag = prefix.replace(/[^A-Za-z0-9]/g, "").slice(0, 6);
  return `${yyyy}${mm}${dd}${hh}${ii}${tag}${rand}`.slice(0, 64);
}

const NG_PREFIXES: Record<string, string[]> = {
  mtn: [
    "0702", "0703", "0704", "0706", "0707",
    "0803", "0806", "0810", "0813", "0814", "0816",
    "0903", "0906", "0913", "0916",
  ],
  airtel: [
    "0701", "0708",
    "0802", "0808", "0812",
    "0901", "0902", "0904", "0907", "0911", "0912",
  ],
  glo: [
    "0705",
    "0805", "0807", "0811", "0815",
    "0905", "0915",
  ],
  "9mobile": [
    "0809", "0817", "0818",
    "0908", "0909",
  ],
};

function normalizeCarrier(code: string): string {
  const c = code.trim().toLowerCase();
  if (c === "etisalat") return "9mobile";
  return c;
}

function toLocalNgPhone(raw: string): string {
  let d = String(raw ?? "").replace(/\D/g, "");
  if (d.startsWith("2340") && d.length === 14) d = `0${d.slice(4)}`;
  else if (d.startsWith("234") && d.length === 13) d = `0${d.slice(3)}`;
  else if (!d.startsWith("0") && d.length === 10) d = `0${d}`;
  return d;
}

function detectNgNetwork(raw: string): string | null {
  const local = toLocalNgPhone(raw);
  if (local.length < 4) return null;
  const prefix = local.slice(0, 4);
  for (const [carrier, prefixes] of Object.entries(NG_PREFIXES)) {
    if (prefixes.includes(prefix)) return carrier;
  }
  return null;
}

function mapToServiceId(serviceType: string, rawProvider: string): string {
  const type = serviceType.trim().toLowerCase();
  const p = rawProvider.trim().toLowerCase();

  if (type === "airtime") {
    if (p === "9mobile" || p === "etisalat") return "etisalat";
    return p;
  }
  if (type === "data") {
    if (p.includes("9mobile") || p.includes("etisalat")) return "etisalat-data";
    if (p.includes("smile")) return "smile-direct";
    if (p.endsWith("-data")) return p;
    return `${p}-data`;
  }
  if (type === "smile") return "smile-direct";
  if (type === "waec") return "waec";
  if (type === "jamb") return "jamb";
  if (type === "cable tv") return p;
  if (type === "electricity") return p;
  if (type === "betting") return p;
  return p;
}

function advanceDate(fromIso: string | null, frequency: string): string {
  const now = Date.now();
  const d = fromIso ? new Date(fromIso) : new Date(now);
  if (Number.isNaN(d.getTime())) return new Date(now + 86400000).toISOString();

  const step = () => {
    if (frequency === "daily") d.setUTCDate(d.getUTCDate() + 1);
    else if (frequency === "weekly") d.setUTCDate(d.getUTCDate() + 7);
    else d.setUTCMonth(d.getUTCMonth() + 1);
  };

  step();
  let guard = 0;
  while (d.getTime() <= now && guard < 36) {
    step();
    guard++;
  }
  return d.toISOString();
}

async function resolveBaseCost(
  supabase: any,
  providerCode: string,
  serviceType: string,
  rawProvider: string,
  packageCode: string | null,
  fallbackAmount: number,
): Promise<number> {
  if (!packageCode) return fallbackAmount;
  const serviceId = rawProvider.trim().toLowerCase().replace(/-data$/, "").replace(/^etisalat$/, "9mobile");
  const { data } = await supabase
    .from("provider_packages_cache")
    .select("base_amount")
    .eq("provider_code", providerCode)
    .ilike("service_type", serviceType)
    .eq("service_id", serviceId)
    .eq("package_code", packageCode.trim())
    .maybeSingle();
  const n = Number(data?.base_amount);
  return Number.isFinite(n) && n > 0 ? n : fallbackAmount;
}

async function getActiveVendingGateway(supabase: any): Promise<{ code: string; label: string } | null> {
  const { data } = await supabase
    .from("provider_configs")
    .select("id, is_active, is_primary")
    .eq("category", "vending");
  const list = Array.isArray(data) ? data.filter((p) => p.is_active) : [];
  const active = list.find((p) => p.is_primary) ?? list[0];
  if (!active) return null;
  const code = String(active.id).toLowerCase();
  return { code, label: code === "vtpass" ? "VTPass" : "ClubKonnect" };
}

async function invokeVend(params: {
  userId: string;
  serviceType: string;
  providerName: string;
  target: string;
  amount: number;
  variationCode?: string | null;
  requestId: string;
  memo: string;
}): Promise<{ outcome: "delivered" | "pending" | "failed"; txId: string; message: string; token: string | null }> {
  const serviceID = mapToServiceId(params.serviceType, params.providerName);
  const body: Record<string, unknown> = {
    user_id: params.userId,
    serviceID,
    billersCode: params.target,
    phone: params.target,
    amount: params.amount,
    request_id: params.requestId,
    memo: params.memo.slice(0, 120),
  };
  if (params.variationCode) {
    body.variation_code = params.variationCode;
    if (params.serviceType.toLowerCase() === "electricity") {
      body.type = params.variationCode.toLowerCase() === "postpaid" ? "postpaid" : "prepaid";
    }
  }

  try {
    const res = await fetch(`${SUPABASE_URL}/functions/v1/vtpass`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${SUPABASE_SERVICE_ROLE_KEY}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ endpoint: "pay", body }),
    });
    const json = await res.json().catch(() => ({}));
    const tx = json?.content?.transactions ?? {};
    const status = String(tx?.status ?? "").toLowerCase();
    const txId = String(tx?.transactionId ?? tx?.requestId ?? params.requestId);
    const msg = String(json?.response_description ?? json?.error ?? "Unknown provider response").slice(0, 220);
    const token = tx?.carddetails ?? tx?.token ?? null;

    if (status === "delivered" || status === "success") {
      return { outcome: "delivered", txId, message: msg, token: token ? String(token) : null };
    }
    if (status === "pending" || json?.code === "099") {
      return { outcome: "pending", txId, message: msg, token: token ? String(token) : null };
    }
    return { outcome: "failed", txId: "", message: msg, token: null };
  } catch (err: any) {
    return {
      outcome: "pending",
      txId: params.requestId,
      message: `Network timeout during auto-execution: ${err?.message ?? err}`,
      token: null,
    };
  }
}

async function getUserLang(supabase: any, profileId: string): Promise<string> {
  const { data } = await supabase
    .from("profiles")
    .select("preferred_language")
    .eq("id", profileId)
    .maybeSingle();
  const code = String(data?.preferred_language ?? "en").toLowerCase();
  return ["ha", "ig", "yo"].includes(code) ? code : "en";
}

function localizedBudgetFail(lang: string, stopAuto: boolean, title: string, reason: string, locked: string, attempts: number) {
  if (lang === "ha") {
    return {
      title: stopAuto ? "Biyan da Aka Tsara Ya Gaza" : "Ana Sake Gwada Biyan da Aka Tsara",
      body: stopAuto
        ? `${title} bai yiwu ba (${reason}). Kuɗinka ₦${locked} yana nan lafiya a kulle don sake gwadawa ko buɗewa.`
        : `${title} ya gaza a gwaji ${attempts}/3 (${reason}). Za a sake gwadawa bayan minti 15.`,
    };
  }
  if (lang === "ig") {
    return {
      title: stopAuto ? "Ịkwụ Ụgwọ A Haziri Adaghị" : "Na-anwa Ịkwụ Ụgwọ A Haziri Ọzọ",
      body: stopAuto
        ? `${title} enweghị ike ịga nke ọma (${reason}). Ego gị ₦${locked} ka dị nchebe ka ị nwaa ọzọ ma ọ bụ kpọghee ya.`
        : `${title} dara na nnwale ${attempts}/3 (${reason}). Ga-anwa ọzọ na nkeji 15.`,
    };
  }
  if (lang === "yo") {
    return {
      title: stopAuto ? "Sísan Owó Tí A Ṣètò Kùnà" : "Ń Gbìyànjú Sísan Owó Tí A Ṣètò Lẹ́ẹ̀kan Si",
      body: stopAuto
        ? `${title} kò lè ṣẹ (${reason}). Owó rẹ ₦${locked} wà ní ààbò fún títún gbìyànjú tàbí títú sílẹ̀.`
        : `${title} kùnà ní ìgbìyànjú ${attempts}/3 (${reason}). A máa tún gbìyànjú lẹ́yìn ìṣẹ́jú 15.`,
    };
  }
  return {
    title: stopAuto ? "Scheduled Subscription Failed" : "Scheduled Subscription Retrying",
    body: stopAuto
      ? `${title} could not execute (${reason}). Your ₦${locked} remains safely locked so you can retry or unlock it.`
      : `${title} failed attempt ${attempts}/3 (${reason}). Will retry in 15 minutes.`,
  };
}

function localizedBudgetDone(lang: string, isSuccess: boolean, title: string, spend: string, target: string, cbEarned: number, gatewayLabel: string) {
  const cbText = cbEarned > 0 ? ` +₦${cbEarned.toFixed(2)} cashback!` : "";
  if (lang === "ha") {
    return {
      title: isSuccess ? "Biyan da Aka Tsara Ya Kammala" : "Ana Gudanar da Biyan da Aka Tsara",
      body: isSuccess
        ? `${title} (₦${spend}) ya gudana kai tsaye don ${target}.${cbText}`
        : `${title} (₦${spend}) an tura shi zuwa ${gatewayLabel} kuma yana jiran tabbatarwa.`,
    };
  }
  if (lang === "ig") {
    return {
      title: isSuccess ? "Ịkwụ Ụgwọ A Haziri Emechaala" : "Na-eme Ịkwụ Ụgwọ A Haziri",
      body: isSuccess
        ? `${title} (₦${spend}) mere onwe ya maka ${target}.${cbText}`
        : `E zigara ${title} (₦${spend}) na ${gatewayLabel}, na-echere nkwenye.`,
    };
  }
  if (lang === "yo") {
    return {
      title: isSuccess ? "Sísan Owó Tí A Ṣètò Parí" : "Sísan Owó Tí A Ṣètò Ń Lọ Lọ́wọ́",
      body: isSuccess
        ? `${title} (₦${spend}) ṣẹ fúnra rẹ̀ fún ${target}.${cbText}`
        : `A ti fi ${title} (₦${spend}) ránṣẹ́ sí ${gatewayLabel}, ó ń dúró de ìfọwọ́sowọ́pọ̀.`,
    };
  }
  return {
    title: isSuccess ? "Scheduled Subscription Completed" : "Scheduled Subscription Processing",
    body: isSuccess
      ? `${title} (₦${spend}) executed automatically for ${target}.${cbEarned > 0 ? ` +₦${cbEarned.toFixed(2)} cashback earned!` : ""}`
      : `${title} (₦${spend}) was submitted to ${gatewayLabel} and is awaiting confirmation.`,
  };
}

function localizedBulkPause(lang: string, shouldPause: boolean, title: string, reason: string) {
  if (lang === "ha") {
    return {
      title: shouldPause ? "An Dakatar da Aikin Bulk Sub" : "Ana Sake Gwada Aikin Bulk Sub",
      body: `${title}: ${reason}`,
    };
  }
  if (lang === "ig") {
    return {
      title: shouldPause ? "A Kwụsịtụla Bulk Sub A Haziri" : "Na-anwa Bulk Sub A Haziri Ọzọ",
      body: `${title}: ${reason}`,
    };
  }
  if (lang === "yo") {
    return {
      title: shouldPause ? "A Ti Dá Bulk Sub Tí A Ṣètò Dúró" : "Ń Tún Gbìyànjú Bulk Sub Tí A Ṣètò",
      body: `${title}: ${reason}`,
    };
  }
  return {
    title: shouldPause ? "Scheduled Bulk Run Paused" : "Scheduled Bulk Run Retrying",
    body: `${title}: ${reason}`,
  };
}

function localizedBulkDone(lang: string, title: string, okCount: number, pendingCount: number, failCount: number) {
  if (lang === "ha") {
    return {
      title: "Aikin Bulk Sub da Aka Tsara Ya Kammala",
      body: `${title}: ${okCount} sun yi nasara, ${pendingCount} suna jira, ${failCount} sun gaza.`,
    };
  }
  if (lang === "ig") {
    return {
      title: "Bulk Sub A Haziri Emechaala",
      body: `${title}: ${okCount} gara nke ọma, ${pendingCount} na-echere, ${failCount} dara.`,
    };
  }
  if (lang === "yo") {
    return {
      title: "Bulk Sub Tí A Ṣètò Ti Parí",
      body: `${title}: ${okCount} ṣe àṣeyọrí, ${pendingCount} ń dúró, ${failCount} kùnà.`,
    };
  }
  return {
    title: "Scheduled Bulk Run Finished",
    body: `${title}: ${okCount} succeeded, ${pendingCount} pending, ${failCount} failed.`,
  };
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return jsonResp({ error: "Method not allowed" }, 405);
  }

  const adminSupabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

  // Auth: service role bearer, Vault cron secret (x-cron-secret), or admin JWT
  const authHeader = req.headers.get("Authorization") ?? "";
  const bearer = authHeader.startsWith("Bearer ") ? authHeader.substring(7).trim() : "";
  const cronSecret = (req.headers.get("x-cron-secret") ?? "").trim();

  let authorized = false;
  if (bearer && SUPABASE_SERVICE_ROLE_KEY && constantTimeEquals(bearer, SUPABASE_SERVICE_ROLE_KEY)) {
    authorized = true;
  } else if (cronSecret) {
    const { data: ok } = await adminSupabase.rpc("verify_cron_secret", { p_token: cronSecret });
    authorized = ok === true;
  } else if (bearer) {
    const { data: { user }, error } = await adminSupabase.auth.getUser(bearer);
    if (!error && user) {
      const { data: isAdmin } = await adminSupabase.rpc("is_admin", { user_id: user.id });
      authorized = isAdmin === true;
    }
  }

  if (!authorized) {
    return jsonResp({ error: "Unauthorized" }, 401);
  }

  try {
    const gw = await getActiveVendingGateway(adminSupabase);
    const budgetResults: Array<Record<string, unknown>> = [];
    const bulkResults: Array<Record<string, unknown>> = [];

    // 1. Process due automatic budgets
    const { data: dueBudgets, error: bErr } = await adminSupabase.rpc("claim_due_budgets", { p_limit: 10 });
    if (bErr) {
      console.error("claim_due_budgets failed:", bErr);
      return jsonResp({ error: bErr.message }, 500);
    }

    for (const budget of (dueBudgets ?? [])) {
      const nowIso = new Date().toISOString();
      const spendAmount = Number(budget.subscription_cost ?? budget.amount);
      const lockedAmount = Number(budget.amount);
      const freq = String(budget.frequency || "one_time");
      const target = String(budget.target ?? "").trim();
      const providerName = String(budget.provider_name ?? "").trim();
      const attempts = Number(budget.attempt_count ?? 1);

      const failBudget = async (reason: string, logTx: boolean) => {
        const stopAuto = freq === "one_time" || attempts >= 3;
        await adminSupabase
          .from("budgets")
          .update({
            is_automatic: !stopAuto,
            next_run_date: stopAuto ? null : new Date(Date.now() + 15 * 60 * 1000).toISOString(),
            last_run_at: nowIso,
            last_error: reason.slice(0, 300),
            processing_until: null,
          })
          .eq("id", budget.id);

        if (logTx) {
          await adminSupabase.from("transactions").insert({
            profile_id: budget.profile_id,
            title: budget.title,
            subtitle: `Auto-run failed: ${reason}`.slice(0, 240),
            amount: -spendAmount,
            category: "bills",
            status: "failed",
            reference: `AUTO-FAIL-${Date.now()}-${Math.floor(Math.random() * 8999 + 1000)}`,
            provider: gw?.label ?? "System",
          });
        }

        const bLang = await getUserLang(adminSupabase, budget.profile_id);
        const failMsg = localizedBudgetFail(bLang, stopAuto, budget.title, reason, lockedAmount.toFixed(2), attempts);
        await adminSupabase.from("notifications").insert({
          profile_id: budget.profile_id,
          title: failMsg.title,
          body: failMsg.body,
          category: "transactions",
          is_read: false,
        });

        budgetResults.push({ id: budget.id, title: budget.title, outcome: "failed", reason, stopped: stopAuto });
      };

      if (!gw) {
        await failBudget("Utility vending is temporarily disabled by administrator.", false);
        continue;
      }
      if (!target || !providerName || !Number.isFinite(spendAmount) || spendAmount <= 0) {
        await failBudget("Incomplete target or provider details on budget.", false);
        continue;
      }
      if (spendAmount > lockedAmount + 0.001) {
        await failBudget("Locked budget balance is below the subscription cost.", false);
        continue;
      }

      const baseCost = await resolveBaseCost(
        adminSupabase,
        gw.code,
        String(budget.service_type),
        providerName,
        budget.variation_code ?? null,
        spendAmount,
      );

      // For variable-amount services (Airtime/Betting/Electricity), vend wholesale/base amount when available
      const vendAmount = baseCost > 0 ? baseCost : spendAmount;
      const reqId = generateRequestId("BGT");
      const vend = await invokeVend({
        userId: budget.profile_id,
        serviceType: String(budget.service_type),
        providerName,
        target,
        amount: vendAmount,
        variationCode: budget.variation_code ?? null,
        requestId: reqId,
        memo: `Scheduled: ${budget.title}`,
      });

      if (vend.outcome === "failed") {
        await failBudget(vend.message, true);
        continue;
      }

      const txStatus = vend.outcome === "delivered" ? "success" : "pending";
      const ref = `AUTO-BGT-${reqId}`;
      const details = vend.token
        ? `Auto Budget: ${budget.service_type} • Target: ${target} • Token: ${vend.token}`
        : `Auto Budget: ${budget.service_type} • Target: ${target}${txStatus === "pending" ? " (Awaiting confirmation)" : ""}`;

      const { data: settleRes, error: sErr } = await adminSupabase.rpc("settle_scheduled_bill", {
        p_profile_id: budget.profile_id,
        p_amount: spendAmount,
        p_base_amount: baseCost,
        p_service_name: budget.title,
        p_bill_details: details,
        p_gateway: gw.label,
        p_reference: ref,
        p_vendor_reference: vend.txId || reqId,
        p_status: txStatus,
        p_service_type: String(budget.service_type),
        p_provider_name: providerName,
        p_package_code: budget.variation_code ?? null,
        p_budget_id: budget.id,
      });

      if (sErr || !settleRes?.success) {
        const msg = sErr?.message || settleRes?.message || "Settlement failed after vend.";
        await adminSupabase
          .from("budgets")
          .update({
            is_automatic: false,
            last_run_at: nowIso,
            last_error: msg,
            processing_until: null,
          })
          .eq("id", budget.id);
        budgetResults.push({ id: budget.id, title: budget.title, outcome: "settle_error", error: msg });
        continue;
      }

      const remaining = Number(settleRes?.remaining_budget ?? 0);
      const keepAuto = freq !== "one_time" && remaining >= spendAmount - 0.001;
      await adminSupabase
        .from("budgets")
        .update({
          is_automatic: keepAuto,
          next_run_date: keepAuto ? advanceDate(budget.next_run_date, freq) : null,
          last_run_at: nowIso,
          last_error: null,
          attempt_count: 0,
          processing_until: null,
        })
        .eq("id", budget.id);

      const cbEarned = Number(settleRes?.cashback_earned ?? 0);
      const bLang = await getUserLang(adminSupabase, budget.profile_id);
      const doneMsg = localizedBudgetDone(bLang, txStatus === "success", budget.title, spendAmount.toFixed(2), target, cbEarned, gw.label);
      await adminSupabase.from("notifications").insert({
        profile_id: budget.profile_id,
        title: doneMsg.title,
        body: doneMsg.body,
        category: "transactions",
        is_read: false,
      });

      budgetResults.push({ id: budget.id, title: budget.title, outcome: txStatus, vendor_ref: vend.txId || reqId });
    }

    // 2. Process due scheduled bulk subscriptions
    const { data: dueBulks, error: sbErr } = await adminSupabase.rpc("claim_due_bulk_schedules", { p_limit: 5 });
    if (sbErr) {
      console.error("claim_due_bulk_schedules failed:", sbErr);
      return jsonResp({ error: sbErr.message }, 500);
    }

    for (const sub of (dueBulks ?? [])) {
      const nowIso = new Date().toISOString();
      const freq = String(sub.frequency || "one_time");
      const unitAmount = Number(sub.unit_amount ?? 0);
      const attempts = Number(sub.attempt_count ?? 1);

      const pauseSub = async (reason: string) => {
        const shouldPause = freq === "one_time" || attempts >= 3;
        await adminSupabase
          .from("scheduled_bulk_subscriptions")
          .update({
            status: shouldPause ? "paused" : "active",
            next_run_date: shouldPause ? sub.next_run_date : new Date(Date.now() + 15 * 60 * 1000).toISOString(),
            last_run_at: nowIso,
            last_error: reason.slice(0, 300),
            processing_until: null,
          })
          .eq("id", sub.id);

        const sLang = await getUserLang(adminSupabase, sub.profile_id);
        const pauseMsg = localizedBulkPause(sLang, shouldPause, sub.title, reason);
        await adminSupabase.from("notifications").insert({
          profile_id: sub.profile_id,
          title: pauseMsg.title,
          body: pauseMsg.body,
          category: "transactions",
          is_read: false,
        });
        bulkResults.push({ id: sub.id, title: sub.title, outcome: "paused", reason });
      };

      if (!gw) {
        await pauseSub("Utility vending is temporarily disabled by administrator.");
        continue;
      }

      const { data: receivers } = await adminSupabase
        .from("bulk_receivers")
        .select("id, identifier, label, meter_type")
        .eq("list_id", sub.list_id);

      const rawList = Array.isArray(receivers) ? receivers : [];
      if (rawList.length === 0) {
        await pauseSub("No receivers remain in the attached list.");
        continue;
      }

      const subService = String(sub.service_type);
      const subProvider = normalizeCarrier(String(sub.provider_code || "all"));
      const isAirtime = subService === "Airtime";
      const isData = subService === "Data";

      // Filter shared/mixed phone lists safely so Data (or filtered Airtime) only
      // sends to matching carriers, while 'all' Airtime auto-routes each number.
      const list = rawList.filter((r) => {
        if (isData) {
          return detectNgNetwork(String(r.identifier)) === subProvider;
        }
        if (isAirtime) {
          const detected = detectNgNetwork(String(r.identifier));
          if (!detected) return false;
          return subProvider === "all" || detected === subProvider;
        }
        return true;
      });

      if (list.length === 0) {
        await pauseSub(
          isData || (isAirtime && subProvider !== "all")
            ? `No receivers match ${subProvider.toUpperCase()} in this list.`
            : "No valid Nigerian mobile numbers found in this list.",
        );
        continue;
      }

      const totalCost = unitAmount * list.length;
      if (sub.budget_id) {
        const { data: linkedBudget } = await adminSupabase
          .from("budgets")
          .select("amount, status")
          .eq("id", sub.budget_id)
          .maybeSingle();
        if (!linkedBudget || linkedBudget.status !== "active" || Number(linkedBudget.amount) < totalCost) {
          await pauseSub("Linked locked budget has insufficient balance.");
          continue;
        }
      } else {
        const { data: profile } = await adminSupabase
          .from("profiles")
          .select("wallet_balance")
          .eq("id", sub.profile_id)
          .maybeSingle();
        if (!profile || Number(profile.wallet_balance) < totalCost) {
          await pauseSub("Insufficient wallet balance for this bulk run.");
          continue;
        }
      }

      const baseCost = await resolveBaseCost(
        adminSupabase,
        gw.code,
        String(sub.service_type),
        String(sub.provider_code),
        sub.variation_code ?? null,
        unitAmount,
      );

      let okCount = 0;
      let pendingCount = 0;
      let failCount = 0;
      let lastErr = "";

      for (let i = 0; i < list.length; i++) {
        const r = list[i];
        const reqId = generateRequestId(`BK${i}`);
        const variationCode = sub.service_type === "Electricity"
          ? (r.meter_type || "prepaid")
          : (sub.variation_code ?? null);
        const rowProvider = (isAirtime && subProvider === "all")
          ? (detectNgNetwork(String(r.identifier)) ?? subProvider)
          : subProvider;

        const vend = await invokeVend({
          userId: sub.profile_id,
          serviceType: String(sub.service_type),
          providerName: rowProvider,
          target: String(r.identifier),
          amount: baseCost > 0 ? baseCost : unitAmount,
          variationCode,
          requestId: reqId,
          memo: `Auto Bulk: ${sub.title}`,
        });

        if (vend.outcome === "failed") {
          failCount++;
          lastErr = vend.message;
          await adminSupabase.from("transactions").insert({
            profile_id: sub.profile_id,
            title: `${sub.title} (${r.identifier})`,
            subtitle: `Scheduled bulk failed: ${vend.message}`.slice(0, 240),
            amount: -unitAmount,
            category: "bills",
            status: "failed",
            reference: `AUTO-BKF-${reqId}`,
            provider: gw.label,
          });
          continue;
        }

        const txStatus = vend.outcome === "delivered" ? "success" : "pending";
        await adminSupabase.rpc("settle_scheduled_bill", {
          p_profile_id: sub.profile_id,
          p_amount: unitAmount,
          p_base_amount: baseCost,
          p_service_name: `${sub.title} (${r.identifier})`,
          p_bill_details: `Scheduled Bulk: ${sub.service_type} (${rowProvider.toUpperCase()}) • ${r.identifier}${vend.token ? ` • Token: ${vend.token}` : ""}`,
          p_gateway: gw.label,
          p_reference: `AUTO-BK-${reqId}`,
          p_vendor_reference: vend.txId || reqId,
          p_status: txStatus,
          p_service_type: String(sub.service_type),
          p_provider_name: rowProvider,
          p_package_code: variationCode,
          p_budget_id: sub.budget_id ?? null,
        });

        if (txStatus === "success") okCount++;
        else pendingCount++;
      }

      const nextStatus = freq === "one_time"
        ? (okCount + pendingCount > 0 ? "completed" : "paused")
        : "active";

      await adminSupabase
        .from("scheduled_bulk_subscriptions")
        .update({
          status: nextStatus,
          next_run_date: nextStatus === "active" ? advanceDate(sub.next_run_date, freq) : sub.next_run_date,
          last_run_at: nowIso,
          last_error: failCount > 0 ? lastErr.slice(0, 300) : null,
          attempt_count: failCount === list.length ? attempts : 0,
          processing_until: null,
        })
        .eq("id", sub.id);

      const sLang = await getUserLang(adminSupabase, sub.profile_id);
      const bulkDoneMsg = localizedBulkDone(sLang, sub.title, okCount, pendingCount, failCount);
      await adminSupabase.from("notifications").insert({
        profile_id: sub.profile_id,
        title: bulkDoneMsg.title,
        body: bulkDoneMsg.body,
        category: "transactions",
        is_read: false,
      });

      bulkResults.push({ id: sub.id, title: sub.title, okCount, pendingCount, failCount, status: nextStatus });
    }

    return jsonResp({
      status: "ok",
      gateway: gw?.label ?? "DISABLED",
      budgetsProcessed: budgetResults.length,
      bulkProcessed: bulkResults.length,
      budgetResults,
      bulkResults,
    });
  } catch (err: any) {
    console.error("run-scheduled-subscriptions error:", err?.message ?? err);
    return jsonResp({ error: err?.message ?? "Internal server error" }, 500);
  }
});
