import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  ensureVtpassRequestId,
  getVtpassRuntime,
  hasVtpassCreds,
  normalizeVtpassServiceId,
  parseVtpassOrderOutcome,
  vtpassFetch,
} from "./vtpass_adapter.ts";

const CLUBKONNECT_USER_ID = Deno.env.get("CLUBKONNECT_USER_ID") ?? "";
const CLUBKONNECT_API_KEY = Deno.env.get("CLUBKONNECT_API_KEY") ?? "";
const CLUBKONNECT_SANDBOX_USER_ID = Deno.env.get("CLUBKONNECT_SANDBOX_USER_ID") ?? "";
const CLUBKONNECT_SANDBOX_API_KEY = Deno.env.get("CLUBKONNECT_SANDBOX_API_KEY") ?? "";
const CALLBACK_SECRET = Deno.env.get("VEND_CALLBACK_SECRET") ?? "";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

const CK_LIVE_BASE = "https://api.nellobytesystems.com/v1";
const CK_SANDBOX_BASE = "https://sandbox-api.nellobytesystems.com/v1";
const CACHE_TTL_MS = 5 * 60 * 1000;
const REQUEST_TIMEOUT_MS = 18000;

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Content-Type": "application/json",
};

interface ProviderRow {
  id: string;
  is_active: boolean;
  is_primary: boolean;
  environment: string;
}

interface CkRuntime {
  baseUrl: string;
  userId: string;
  apiKey: string;
  environment: "live" | "sandbox";
}

interface CacheEntry {
  expiresAt: number;
  data: any;
}

const catalogCache = new Map<string, CacheEntry>();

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

function getCkRuntime(environment: string): CkRuntime {
  if (environment === "sandbox") {
    return {
      baseUrl: CK_SANDBOX_BASE,
      userId: CLUBKONNECT_SANDBOX_USER_ID || CLUBKONNECT_USER_ID,
      apiKey: CLUBKONNECT_SANDBOX_API_KEY || CLUBKONNECT_API_KEY,
      environment: "sandbox",
    };
  }
  return {
    baseUrl: CK_LIVE_BASE,
    userId: CLUBKONNECT_USER_ID,
    apiKey: CLUBKONNECT_API_KEY,
    environment: "live",
  };
}

function buildCkHeaders(rt: CkRuntime, hasBody: boolean): Record<string, string> {
  const h: Record<string, string> = {
    Authorization: `Bearer ${rt.apiKey}`,
    "X-User-ID": rt.userId,
    Accept: "application/json",
  };
  if (hasBody) h["Content-Type"] = "application/json";
  return h;
}

async function ckFetch(
  rt: CkRuntime,
  path: string,
  options: { method?: "GET" | "POST"; body?: Record<string, string>; timeoutMs?: number } = {},
): Promise<{ ok: boolean; status: number; data: any; requestRef: string | null; timedOut: boolean }> {
  const method = options.method ?? "GET";
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), options.timeoutMs ?? REQUEST_TIMEOUT_MS);

  try {
    const res = await fetch(`${rt.baseUrl}${path}`, {
      method,
      headers: buildCkHeaders(rt, method === "POST"),
      body: method === "POST" ? JSON.stringify(options.body ?? {}) : undefined,
      signal: controller.signal,
    });
    const requestRef = res.headers.get("x-request-reference");
    const rawText = await res.text();
    let parsed: any = {};
    if (rawText) {
      try {
        parsed = JSON.parse(rawText);
      } catch {
        parsed = { raw_error: rawText.slice(0, 180) };
      }
    }
    return { ok: res.ok, status: res.status, data: parsed, requestRef, timedOut: false };
  } catch (err: any) {
    const timedOut = err?.name === "AbortError";
    return {
      ok: false,
      status: timedOut ? 504 : 503,
      data: { status: timedOut ? "TIMEOUT" : "NETWORK_ERROR", message: timedOut ? "Provider request timed out" : "Unable to reach provider" },
      requestRef: null,
      timedOut,
    };
  } finally {
    clearTimeout(timer);
  }
}

async function ckGetCached(rt: CkRuntime, path: string): Promise<any> {
  const key = `${rt.environment}:${path}`;
  const now = Date.now();
  const cached = catalogCache.get(key);
  if (cached && cached.expiresAt > now) {
    return cached.data;
  }
  const res = await ckFetch(rt, path, { method: "GET", timeoutMs: 15000 });
  if (!res.ok) {
    throw new Error(res.data?.message || `ClubKonnect catalog ${path} failed (HTTP ${res.status})`);
  }
  catalogCache.set(key, { expiresAt: now + CACHE_TTL_MS, data: res.data });
  return res.data;
}

async function getVendingRouting(supabase: any): Promise<{
  providers: ProviderRow[];
  activeProvider: ProviderRow | null;
  ck: ProviderRow | null;
  vtp: ProviderRow | null;
}> {
  const { data } = await supabase
    .from("provider_configs")
    .select("id, is_active, is_primary, environment")
    .eq("category", "vending");

  const providers: ProviderRow[] = Array.isArray(data) ? data : [];
  const ck = providers.find((p) => p.id === "clubkonnect") ?? null;
  const vtp = providers.find((p) => p.id === "vtpass") ?? null;
  const activeList = providers.filter((p) => p.is_active);

  if (providers.length === 0) {
    const fallback: ProviderRow = { id: "clubkonnect", is_active: true, is_primary: true, environment: "live" };
    return { providers: [fallback], activeProvider: fallback, ck: fallback, vtp: null };
  }

  const activeProvider = activeList.find((p) => p.is_primary) ?? activeList[0] ?? null;
  return { providers, activeProvider, ck, vtp };
}

function normalizeToken(value: string): string {
  return value.toLowerCase().replace(/[^a-z0-9]/g, "");
}

function sanitizeRequestId(raw: unknown): string {
  const cleaned = String(raw ?? "").replace(/[^A-Za-z0-9_-]/g, "").slice(0, 64);
  if (cleaned.length >= 1) return cleaned;
  return `PL-${Date.now()}-${Math.floor(Math.random() * 10000)}`;
}

function formatAmount(raw: unknown): string {
  const cleaned = String(raw ?? "").replace(/[₦,\s]/g, "");
  const num = Number(cleaned);
  if (!Number.isFinite(num) || num <= 0) return "";
  return Number.isInteger(num) ? String(num) : num.toFixed(2);
}

function cleanStringField(raw: unknown): string {
  return String(raw ?? "").trim();
}

function extractNetworkKey(serviceID: string): "mtn" | "glo" | "airtel" | "9mobile" {
  const s = serviceID.toLowerCase();
  if (s.includes("glo")) return "glo";
  if (s.includes("airtel")) return "airtel";
  if (s.includes("etisalat") || s.includes("9mobile")) return "9mobile";
  return "mtn";
}

function matchNetworkEntry(list: any[], target: "mtn" | "glo" | "airtel" | "9mobile"): any | null {
  for (const item of list) {
    const name = normalizeToken(String(item?.NETWORK_NAME ?? item?.name ?? ""));
    if (target === "9mobile" && (name.includes("9mobile") || name.includes("etisalat"))) return item;
    if (name.includes(target)) return item;
  }
  return null;
}

async function resolveMobileNetworkId(
  rt: CkRuntime,
  serviceID: string,
  catalogPath: "/airtime/networks" | "/databundle/networks",
): Promise<string> {
  const target = extractNetworkKey(serviceID);
  const catalog = await ckGetCached(rt, catalogPath);
  const list = Array.isArray(catalog?.MOBILE_NETWORK) ? catalog.MOBILE_NETWORK : [];
  const matched = matchNetworkEntry(list, target);
  if (matched?.NETWORK_ID) return String(matched.NETWORK_ID);
  if (target === "glo") return "02";
  if (target === "9mobile") return "03";
  if (target === "airtel") return "04";
  return "01";
}

async function resolveCableProviderId(rt: CkRuntime, serviceID: string): Promise<string> {
  const s = normalizeToken(serviceID);
  const catalog = await ckGetCached(rt, "/cabletv/providers");
  const list = Array.isArray(catalog?.CABLE_TV) ? catalog.CABLE_TV : [];
  for (const item of list) {
    const tvId = normalizeToken(String(item?.TV_ID ?? ""));
    const tvName = normalizeToken(String(item?.TV_NAME ?? ""));
    if ((tvId && s.includes(tvId)) || (tvName && s.includes(tvName))) {
      return String(item.TV_ID);
    }
  }
  if (s.includes("gotv")) return "gotv";
  if (s.includes("startimes")) return "startimes";
  return "dstv";
}

const DISCO_ALIASES: Array<[string[], string]> = [
  [["ikeja", "ikedc", "ie"], "ikeja"],
  [["eko", "ekedc"], "eko"],
  [["abuja", "aedc"], "abuja"],
  [["kano", "kedco"], "kano"],
  [["portharcourt", "phed"], "portharcourt"],
  [["jos", "jed"], "jos"],
  [["ibadan", "ibedc"], "ibadan"],
  [["kaduna", "kaedco", "kedc"], "kaduna"],
  [["enugu", "eedc"], "enugu"],
  [["benin", "bedc"], "benin"],
  [["yola", "yedc"], "yola"],
  [["aba", "aple", "geometric"], "aba"],
];

function detectDiscoCanonical(input: string): string {
  const norm = normalizeToken(input);
  for (const [aliases, canonical] of DISCO_ALIASES) {
    if (aliases.some((a) => norm.includes(a))) return canonical;
  }
  return norm;
}

async function resolveElectricitySelection(
  rt: CkRuntime,
  serviceID: string,
  meterTypeRaw: string,
): Promise<{ electricCompany: string; meterTypeId: string; meterTypeLabel: string }> {
  const targetDisco = detectDiscoCanonical(serviceID);
  const meterTypeLabel = meterTypeRaw.toLowerCase() === "postpaid" ? "postpaid" : "prepaid";
  const catalog = await ckGetCached(rt, "/electricity/discos");
  const companyMap = catalog?.ELECTRIC_COMPANY && typeof catalog.ELECTRIC_COMPANY === "object"
    ? catalog.ELECTRIC_COMPANY
    : {};

  for (const [groupKey, groupVal] of Object.entries(companyMap)) {
    const entries = Array.isArray(groupVal) ? groupVal : [];
    for (const entry of entries) {
      const entryCanonical = detectDiscoCanonical(`${groupKey} ${entry?.NAME ?? ""}`);
      if (entryCanonical === targetDisco && entry?.ID) {
        const products = Array.isArray(entry?.PRODUCT) ? entry.PRODUCT : [];
        const matchedProd = products.find(
          (p: any) => String(p?.PRODUCT_TYPE ?? "").toLowerCase() === meterTypeLabel,
        );
        return {
          electricCompany: String(entry.ID),
          meterTypeId: matchedProd?.PRODUCT_ID ? String(matchedProd.PRODUCT_ID) : (meterTypeLabel === "postpaid" ? "02" : "01"),
          meterTypeLabel,
        };
      }
    }
  }

  throw new Error(`Electricity provider '${serviceID}' was not found in live ClubKonnect catalogue.`);
}

function isBettingService(serviceID: string): boolean {
  const s = serviceID.toLowerCase();
  return [
    "bet", "nairabet", "bangbet", "betway", "betland", "betking",
    "1xbet", "naijabet", "sportybet", "merrybet", "bet9ja", "msport",
    "livescorebet", "paripesa", "cloudbet", "betgr8", "easywin", "hallabet",
  ].some((k) => s.includes(k));
}

async function resolveBettingCompanyCode(rt: CkRuntime, serviceID: string): Promise<string> {
  const norm = normalizeToken(serviceID);
  const catalog = await ckGetCached(rt, "/betting/providers");
  const list = Array.isArray(catalog?.BETTING_COMPANY) ? catalog.BETTING_COMPANY : [];
  for (const item of list) {
    const codeNorm = normalizeToken(String(item?.PRODUCT_CODE ?? ""));
    const nameNorm = normalizeToken(String(item?.PRODUCT_NAME ?? ""));
    if (
      (codeNorm && (codeNorm === norm || codeNorm.includes(norm))) ||
      (nameNorm && (nameNorm === norm || nameNorm.includes(norm) || norm.includes(nameNorm)))
    ) {
      return String(item.PRODUCT_CODE);
    }
  }
  throw new Error(`Betting provider '${serviceID}' was not found in live ClubKonnect catalogue.`);
}

function extractDataVariations(catalog: any, target: "mtn" | "glo" | "airtel" | "9mobile"): any[] {
  const groups = catalog?.MOBILE_NETWORK && typeof catalog.MOBILE_NETWORK === "object"
    ? catalog.MOBILE_NETWORK
    : {};
  const matches: any[] = [];
  for (const [key, val] of Object.entries(groups)) {
    const norm = normalizeToken(key);
    const isMatch = target === "9mobile"
      ? (norm.includes("9mobile") || norm.includes("etisalat"))
      : norm.includes(target);
    if (!isMatch) continue;
    const entries = Array.isArray(val) ? val : [];
    for (const entry of entries) {
      const products = Array.isArray(entry?.PRODUCT) ? entry.PRODUCT : [];
      for (const p of products) {
        const variationCode = String(p?.PRODUCT_CODE ?? p?.PRODUCT_ID ?? "");
        if (!variationCode) continue;
        matches.push({
          variation_code: variationCode,
          product_id: String(p?.PRODUCT_ID ?? ""),
          name: String(p?.PRODUCT_NAME ?? ""),
          variation_amount: String(p?.PRODUCT_AMOUNT ?? "0"),
          data_type: String(p?.DATA_TYPE ?? ""),
          fixedPrice: "Yes",
        });
      }
    }
  }
  return matches;
}

function extractCableVariations(catalog: any, provider: string): any[] {
  const normTarget = normalizeToken(provider);
  const groups = catalog?.TV_ID && typeof catalog.TV_ID === "object" ? catalog.TV_ID : {};
  const variations: any[] = [];
  for (const [key, val] of Object.entries(groups)) {
    const keyNorm = normalizeToken(key);
    if (!keyNorm.includes(normTarget) && !normTarget.includes(keyNorm)) continue;
    const entries = Array.isArray(val) ? val : [];
    for (const entry of entries) {
      const products = Array.isArray(entry?.PRODUCT) ? entry.PRODUCT : [];
      for (const p of products) {
        variations.push({
          variation_code: String(p?.PACKAGE_ID ?? ""),
          name: String(p?.PACKAGE_NAME ?? ""),
          variation_amount: String(p?.PACKAGE_AMOUNT ?? "0"),
          fixedPrice: "Yes",
        });
      }
    }
  }
  return variations;
}

function parseOrderOutcome(
  httpOk: boolean,
  httpStatus: number,
  data: any,
  fallbackRef: string,
): { outcome: "delivered" | "pending" | "failed"; code: string; description: string; orderId: string; token: string | null; carddetails: string | null } {
  const rawStatus = String(data?.status ?? data?.orderstatus ?? "").toUpperCase();
  const orderId = String(data?.orderid ?? data?.orderId ?? data?.OrderID ?? fallbackRef);
  const remark = String(
    data?.remark ??
    data?.orderremark ??
    data?.message ??
    data?.error ??
    data?.detail ??
    data?.raw_error ??
    "",
  ).trim();
  const token = data?.metertoken ? String(data.metertoken) : (data?.token ? String(data.token) : null);
  const cardRaw = data?.TXN_EPIN ?? data?.TXN_EPIN_DATABUNDLE ?? data?.carddetails ?? null;
  const carddetails = cardRaw == null ? null : (typeof cardRaw === "string" ? cardRaw : JSON.stringify(cardRaw));

  if (httpOk && rawStatus === "ORDER_COMPLETED") {
    return {
      outcome: "delivered",
      code: "000",
      description: remark || "TRANSACTION SUCCESSFUL",
      orderId,
      token,
      carddetails,
    };
  }

  if (
    httpStatus === 202 ||
    rawStatus === "ORDER_RECEIVED" ||
    rawStatus === "ORDER_PENDING" ||
    rawStatus === "ORDER_PROCESSING" ||
    rawStatus === "ORDER_PROCESSED" ||
    rawStatus === "ORDER_STATUS_UNAVAILABLE"
  ) {
    return {
      outcome: "pending",
      code: "099",
      description: remark || "TRANSACTION PENDING — Waiting for operator confirmation.",
      orderId,
      token,
      carddetails,
    };
  }

  // IIS/upstream HTTP 503 with empty status/orderid ("The service is unavailable.")
  // means ClubKonnect never accepted the order -> safe zero-debit failure.
  if (
    httpStatus === 503 &&
    !rawStatus &&
    !data?.orderid &&
    !data?.OrderID &&
    remark.toLowerCase().includes("service is unavailable")
  ) {
    return {
      outcome: "failed",
      code: "SERVICE_UNAVAILABLE",
      description: "Provider is temporarily unavailable. Your wallet was not charged — please try again shortly.",
      orderId: "",
      token: null,
      carddetails: null,
    };
  }

  if (
    data?.outcome === "UNKNOWN" ||
    rawStatus === "REQUEST_OUTCOME_PENDING_REVIEW" ||
    httpStatus === 429 ||
    httpStatus === 502 ||
    httpStatus === 503 ||
    httpStatus === 504 ||
    rawStatus === "TIMEOUT" ||
    rawStatus === "NETWORK_ERROR"
  ) {
    return {
      outcome: "pending",
      code: "099",
      description: remark || "Transaction outcome is being verified. Do not retry payment yet.",
      orderId,
      token: null,
      carddetails: null,
    };
  }

  if (
    rawStatus === "ORDER_FAILED" ||
    rawStatus === "ORDER_CANCELLED" ||
    rawStatus === "ORDER_REFUNDED" ||
    rawStatus === "ORDER_FINISHED_WITH_FAILURES" ||
    rawStatus === "REQUEST_ID_CONFLICT" ||
    rawStatus === "INSUFFICIENT_BALANCE" ||
    rawStatus === "AUTHENTICATION_FAILED" ||
    rawStatus.startsWith("INVALID_") ||
    rawStatus.startsWith("MISSING_") ||
    !httpOk
  ) {
    return {
      outcome: "failed",
      code: rawStatus || `HTTP_${httpStatus}`,
      description: remark || rawStatus || "Transaction was declined by provider.",
      orderId: data?.orderid ? String(data.orderid) : "",
      token: null,
      carddetails: null,
    };
  }

  return {
    outcome: "pending",
    code: "099",
    description: remark || "TRANSACTION PENDING — Waiting for operator confirmation.",
    orderId,
    token,
    carddetails,
  };
}

async function queryCkLegacy(rt: CkRuntime, param: "OrderID" | "RequestID", reference: string) {
  const params = new URLSearchParams({
    UserID: rt.userId,
    APIKey: rt.apiKey,
    [param]: reference.trim(),
  });
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 8000);
  try {
    const legRes = await fetch(`https://www.nellobytesystems.com/APIQueryV1.asp?${params.toString()}`, {
      method: "GET",
      headers: { Accept: "application/json" },
      signal: controller.signal,
    });
    const legText = await legRes.text();
    let legParsed: any = {};
    if (legText) {
      try {
        legParsed = JSON.parse(legText);
      } catch {
        legParsed = { raw_error: legText.slice(0, 180) };
      }
    }
    return {
      ok: legRes.ok,
      status: legRes.status,
      data: legParsed,
      requestRef: legRes.headers.get("x-request-reference"),
      timedOut: false,
    };
  } catch (err: any) {
    const timedOut = err?.name === "AbortError";
    return {
      ok: false,
      status: timedOut ? 504 : 503,
      data: { status: timedOut ? "TIMEOUT" : "NETWORK_ERROR", message: timedOut ? "Provider query timed out" : "Unable to reach provider" },
      requestRef: null,
      timedOut,
    };
  } finally {
    clearTimeout(timer);
  }
}

async function queryCkOrder(rt: CkRuntime, reference: string) {
  const cleanRef = reference.trim();
  const safeRef = encodeURIComponent(cleanRef);
  const isNotFound = (r: { status: number; data: any }) =>
    r.status === 404 || String(r.data?.status ?? r.data?.orderstatus ?? "").toUpperCase() === "ORDER_NOT_FOUND";
  const isUnauthorizedHtml = (r: { status: number; data: any }) =>
    r.status === 401 && String(r.data?.raw_error ?? "").toLowerCase().includes("access is denied");

  let res = await ckFetch(rt, `/orders?OrderID=${safeRef}`, { method: "GET", timeoutMs: 6500 });
  if (isNotFound(res)) {
    const byReq = await ckFetch(rt, `/orders?RequestID=${safeRef}`, { method: "GET", timeoutMs: 6500 });
    if (!isNotFound(byReq) || byReq.ok) res = byReq;
  }

  // Fallback to legacy APIQueryV1.asp on live when REST v1 returns IIS 401 HTML or ORDER_NOT_FOUND
  if (rt.environment === "live" && (isUnauthorizedHtml(res) || isNotFound(res))) {
    const legOrder = await queryCkLegacy(rt, "OrderID", cleanRef);
    if (!isNotFound(legOrder) && legOrder.data?.status) return legOrder;
    const legReq = await queryCkLegacy(rt, "RequestID", cleanRef);
    if (!isNotFound(legReq) && legReq.data?.status) return legReq;
    if (isUnauthorizedHtml(res)) return legOrder;
  }
  return res;
}

async function applyTxUpdate(
  supabase: any,
  tx: { id: string; profile_id: string; title: string; amount: number; status: string },
  finalStatus: "success" | "failed",
  remark: string,
  token: string | null,
  sourceLabel: string,
  vendorReference?: string,
) {
  if (tx.status === "success" || tx.status === "failed") return;

  const subtitle = token
    ? `${remark || "Transaction completed."} Token: ${token}`
    : (remark || (finalStatus === "success" ? "Transaction completed successfully." : "Transaction failed."));

  const updateFields: Record<string, string> = {
    status: finalStatus,
    subtitle,
  };
  if (vendorReference) updateFields.vendor_reference = vendorReference;

  const { error: updateErr } = await supabase
    .from("transactions")
    .update(updateFields)
    .eq("id", tx.id)
    .eq("status", "pending");

  if (updateErr) {
    console.error(`Failed to update transaction ${tx.id}:`, updateErr);
    return;
  }

  await supabase
    .from("support_tickets")
    .update({
      status: finalStatus === "success" ? "resolved" : "escalated",
      description: `Auto-updated by ${sourceLabel}. Remark: ${subtitle}`,
    })
    .eq("transaction_id", tx.id);

  // Keep settlement_ledger reconciliation status in sync when pending bills resolve
  await supabase
    .from("settlement_ledger")
    .update({
      reconciliation_status: finalStatus === "success" ? "matched" : "discrepancy",
      ...(finalStatus === "failed"
        ? { net_profit: 0, notes: `Provider reported failed via ${sourceLabel}; review & refund user` }
        : { notes: `Settled as delivered via ${sourceLabel}` }),
    })
    .eq("transaction_id", tx.id)
    .eq("entry_type", "bill_sale");

  // Award cashback idempotently once a previously-pending bill confirms delivery
  let cashbackEarned = 0;
  if (finalStatus === "success") {
    const { data: cbRes, error: cbErr } = await supabase.rpc("award_pending_bill_cashback", {
      p_tx_id: tx.id,
    });
    if (cbErr) {
      console.error(`Cashback award failed for ${tx.id}:`, cbErr.message);
    } else {
      cashbackEarned = Number(cbRes?.cashback_earned ?? 0);
    }
  }

  const { data: userProfile } = await supabase
    .from("profiles")
    .select("preferred_language")
    .eq("id", tx.profile_id)
    .maybeSingle();
  const lang = String(userProfile?.preferred_language ?? "en").toLowerCase();
  const absAmt = Math.abs(tx.amount);

  let notifTitle: string;
  let notifBody: string;
  if (lang === "ha") {
    notifTitle = finalStatus === "success" ? "Biya Ya Yi Nasara" : "Biya Ya Gaza";
    notifBody = finalStatus === "success"
      ? (cashbackEarned > 0
        ? `Biyan kuɗinka na ₦${absAmt} don ${tx.title} ya yi nasara (+₦${cashbackEarned.toFixed(2)} cashback!). ${subtitle}`
        : `Biyan kuɗinka na ₦${absAmt} don ${tx.title} ya yi nasara. ${subtitle}`)
      : `Biyan kuɗinka na ₦${absAmt} don ${tx.title} ya gaza. ${subtitle}`;
  } else if (lang === "ig") {
    notifTitle = finalStatus === "success" ? "Ịkwụ Ụgwọ Gara Nke Ọma" : "Ịkwụ Ụgwọ Adaghị";
    notifBody = finalStatus === "success"
      ? (cashbackEarned > 0
        ? `Ịkwụ ụgwọ gị nke ₦${absAmt} maka ${tx.title} gara nke ọma (+₦${cashbackEarned.toFixed(2)} cashback!). ${subtitle}`
        : `Ịkwụ ụgwọ gị nke ₦${absAmt} maka ${tx.title} gara nke ọma. ${subtitle}`)
      : `Ịkwụ ụgwọ gị nke ₦${absAmt} maka ${tx.title} adaghị. ${subtitle}`;
  } else if (lang === "yo") {
    notifTitle = finalStatus === "success" ? "Sísan Owó Ṣe Àṣeyọrí" : "Sísan Owó Kùnà";
    notifBody = finalStatus === "success"
      ? (cashbackEarned > 0
        ? `Sísan owó rẹ ti ₦${absAmt} fún ${tx.title} ṣe àṣeyọrí (+₦${cashbackEarned.toFixed(2)} cashback!). ${subtitle}`
        : `Sísan owó rẹ ti ₦${absAmt} fún ${tx.title} ṣe àṣeyọrí. ${subtitle}`)
      : `Sísan owó rẹ ti ₦${absAmt} fún ${tx.title} kùnà. ${subtitle}`;
  } else {
    notifTitle = finalStatus === "success" ? "Payment Successful" : "Payment Failed";
    notifBody = cashbackEarned > 0
      ? `Your payment of ₦${absAmt} for ${tx.title} was successful (+₦${cashbackEarned.toFixed(2)} cashback earned!). ${subtitle}`
      : `Your payment of ₦${absAmt} for ${tx.title} was ${finalStatus}. ${subtitle}`;
  }

  await supabase.from("notifications").insert({
    profile_id: tx.profile_id,
    title: notifTitle,
    body: notifBody,
    category: "transactions",
    is_read: false,
  });
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", {
      headers: {
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
        "Access-Control-Allow-Methods": "POST, GET, OPTIONS",
      },
    });
  }

  const adminSupabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
  const reqUrl = new URL(req.url);

  try {
    // A. VTPass Transaction Update Webhook (POST ?source=vtpass&token=<VEND_CALLBACK_SECRET>)
    if (req.method === "POST" && reqUrl.searchParams.get("source") === "vtpass") {
      const callbackToken = reqUrl.searchParams.get("token") ?? "";
      if (!CALLBACK_SECRET || !constantTimeEquals(callbackToken, CALLBACK_SECRET)) {
        return jsonResp({ error: "Unauthorized VTPass webhook" }, 401);
      }

      const event = await req.json();
      const requestId = cleanStringField(event?.data?.requestId).replace(/[^A-Za-z0-9_-]/g, "").slice(0, 64);
      if (event?.type === "transaction-update" && requestId) {
        const routing = await getVendingRouting(adminSupabase);
        const vtpRt = getVtpassRuntime(routing.vtp?.environment ?? "live");
        if (hasVtpassCreds(vtpRt, "POST")) {
          // Re-verify directly with VTPass /requery instead of trusting webhook body
          const qRes = await vtpassFetch(vtpRt, "/requery", {
            method: "POST",
            body: { request_id: requestId },
            timeoutMs: 15000,
          });
          const parsed = parseVtpassOrderOutcome(qRes.ok, qRes.status, qRes.data, requestId);
          if (parsed.outcome !== "pending") {
            const safeOrderId = (parsed.orderId || "").replace(/[^A-Za-z0-9_-]/g, "").slice(0, 64);
            const filters = [`vendor_reference.eq.${requestId}`, `reference.eq.${requestId}`];
            if (safeOrderId && safeOrderId !== requestId) filters.unshift(`vendor_reference.eq.${safeOrderId}`);
            const { data: tx } = await adminSupabase
              .from("transactions")
              .select("id, profile_id, title, amount, status")
              .or(filters.join(","))
              .maybeSingle();

            if (tx) {
              await applyTxUpdate(
                adminSupabase,
                tx,
                parsed.outcome === "delivered" ? "success" : "failed",
                parsed.description,
                parsed.token,
                "VTPass webhook",
                parsed.orderId || requestId,
              );
            }
          }
        }
      }
      // VTPass expects {"response": "success"} promptly
      return jsonResp({ response: "success" }, 200);
    }

    // B. ClubKonnect GET callback (re-queries REST v1 order status; never trusts query params)
    if (req.method === "GET") {
      const orderId = reqUrl.searchParams.get("orderid") ?? reqUrl.searchParams.get("requestid") ?? "";
      const callbackToken = reqUrl.searchParams.get("token") ?? "";

      if (!CALLBACK_SECRET || !constantTimeEquals(callbackToken, CALLBACK_SECRET)) {
        console.error("Rejected ClubKonnect callback: missing or invalid token");
        return jsonResp({ error: "Unauthorized callback" }, 401);
      }

      if (orderId) {
        const routing = await getVendingRouting(adminSupabase);
        const rt = getCkRuntime(routing.ck?.environment ?? "live");
        if (!rt.userId || !rt.apiKey) {
          return jsonResp({ error: "ClubKonnect credentials not configured" }, 500);
        }

        const qRes = await queryCkOrder(rt, orderId);
        if (!qRes.ok && qRes.status !== 404) {
          return jsonResp({ error: "Failed to verify order status" }, 502);
        }

        const parsed = parseOrderOutcome(qRes.ok, qRes.status, qRes.data, orderId);
        if (parsed.outcome !== "pending") {
          const { data: tx } = await adminSupabase
            .from("transactions")
            .select("id, profile_id, title, amount, status")
            .eq("vendor_reference", orderId)
            .maybeSingle();

          if (tx) {
            await applyTxUpdate(
              adminSupabase,
              tx,
              parsed.outcome === "delivered" ? "success" : "failed",
              parsed.description,
              parsed.token,
              "ClubKonnect callback",
            );
          }
        }
      }

      return jsonResp({ status: "acknowledged" }, 200);
    }

    // C. Require valid Supabase user JWT (or internal service role key) for all POST actions
    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) {
      return jsonResp({ error: "Missing authorization token" }, 401);
    }
    const jwtToken = authHeader.substring(7);
    const isServiceRole = Boolean(
      SUPABASE_SERVICE_ROLE_KEY && constantTimeEquals(jwtToken, SUPABASE_SERVICE_ROLE_KEY),
    );
    let authUser: { id: string } | null = null;
    if (!isServiceRole) {
      const { data: { user }, error: authErr } = await adminSupabase.auth.getUser(jwtToken);
      if (authErr || !user) {
        return jsonResp({ error: "Invalid authorization token" }, 401);
      }
      authUser = user;
    }

    const payload = await req.json();
    const endpoint = String(payload?.endpoint ?? "");
    const body = payload?.body && typeof payload.body === "object" ? payload.body : {};
    const routing = await getVendingRouting(adminSupabase);
    const useVtpass = routing.activeProvider?.id === "vtpass";
    const ckEnv = routing.ck?.environment ?? "live";
    const vtpEnv = routing.vtp?.environment ?? "live";
    const ckRt = getCkRuntime(ckEnv);
    const vtpRt = getVtpassRuntime(vtpEnv);

    console.log(`Vending Request - Endpoint: ${endpoint}, Active: ${routing.activeProvider?.id ?? "DISABLED"}, Env: ${useVtpass ? vtpEnv : ckEnv}`);

    const ensureCkCreds = (): Response | null => {
      if (!ckRt.userId || !ckRt.apiKey) {
        return jsonResp({
          code: "016",
          response_description: "ClubKonnect credentials are not configured on the server.",
        }, 500);
      }
      return null;
    };

    const ensureVtpCreds = (method: "GET" | "POST"): Response | null => {
      if (!hasVtpassCreds(vtpRt, method)) {
        return jsonResp({
          code: "018",
          response_description: `VTPass ${method === "GET" ? "API/Public" : "API/Secret"} keys are not configured yet. Add them in Supabase secrets to activate VTPass.`,
          content: { transactions: { status: "failed" } },
        });
      }
      return null;
    };

    // 0. Admin/Staff catalog sync into public.provider_packages_cache (fetches BOTH ClubKonnect & VTPass)
    if (endpoint === "sync-catalog") {
      if (!isServiceRole) {
        const { data: isStaff } = await adminSupabase.rpc("is_staff", { user_id: authUser!.id });
        if (!isStaff) {
          return jsonResp({ error: "Forbidden: Staff/Admin access required" }, 403);
        }
      }

      const targetProvider = cleanStringField(body.provider).toLowerCase() || "all";
      const nowIso = new Date().toISOString();

      interface CacheRowInput {
        id: string;
        provider_code: "clubkonnect" | "vtpass";
        service_type: string;
        service_id: string;
        package_code: string;
        package_name: string;
        base_amount: number;
        data_type: string;
        is_available: boolean;
        payload_hash: string;
        last_seen_at: string;
        updated_at: string;
      }

      const parseNum = (raw: unknown): number => {
        const cleaned = String(raw ?? "0").replace(/[₦,\s]/g, "");
        const n = Number(cleaned);
        return Number.isFinite(n) && n >= 0 ? Math.round(n * 100) / 100 : 0;
      };

      const makeRow = (
        provider_code: "clubkonnect" | "vtpass",
        service_type: string,
        service_id: string,
        rawCode: unknown,
        rawName: unknown,
        rawAmount: unknown,
        rawDataType: unknown = "",
      ): CacheRowInput | null => {
        const package_code = String(rawCode ?? "").trim();
        const package_name = String(rawName ?? "").trim();
        if (!package_code || !package_name) return null;
        const svcId = service_id.trim().toLowerCase();
        const base_amount = parseNum(rawAmount);
        const data_type = String(rawDataType ?? "").trim();
        const payload_hash = `${package_name}|${base_amount.toFixed(2)}|${data_type}|1`;
        return {
          id: `${provider_code}|${service_type}|${svcId}|${package_code}`,
          provider_code,
          service_type,
          service_id: svcId,
          package_code,
          package_name,
          base_amount,
          data_type,
          is_available: true,
          payload_hash,
          last_seen_at: nowIso,
          updated_at: nowIso,
        };
      };

      const fetchedRows = new Map<string, CacheRowInput>();
      const succeededBuckets = new Set<string>(); // "provider|service_type|service_id"
      const stats: Record<string, any> = {};

      const addRow = (row: CacheRowInput | null) => {
        if (!row) return;
        fetchedRows.set(row.id, row);
        succeededBuckets.add(`${row.provider_code}|${row.service_type}|${row.service_id}`);
      };

      // A) Sync ClubKonnect live catalog (5 parallel requests cover all networks/cable/smile/exams)
      if ((targetProvider === "all" || targetProvider === "clubkonnect") && ckRt.userId && ckRt.apiKey) {
        const ckErrors: string[] = [];
        let ckCount = 0;
        const beforeCk = fetchedRows.size;

        await Promise.all([
          (async () => {
            try {
              const cat = await ckGetCached(ckRt, "/databundle/plans");
              for (const net of ["mtn", "airtel", "glo", "9mobile"] as const) {
                for (const p of extractDataVariations(cat, net)) {
                  addRow(makeRow("clubkonnect", "Data", net, p.variation_code, p.name, p.variation_amount, p.data_type));
                }
              }
            } catch (e: any) {
              ckErrors.push(`data: ${e?.message ?? e}`);
            }
          })(),
          (async () => {
            try {
              const cat = await ckGetCached(ckRt, "/cabletv/packages");
              for (const tv of ["dstv", "gotv", "startimes"] as const) {
                for (const p of extractCableVariations(cat, tv)) {
                  addRow(makeRow("clubkonnect", "Cable TV", tv, p.variation_code, p.name, p.variation_amount, ""));
                }
              }
            } catch (e: any) {
              ckErrors.push(`cable: ${e?.message ?? e}`);
            }
          })(),
          (async () => {
            try {
              const cat = await ckGetCached(ckRt, "/smile/packages");
              const products = cat?.MOBILE_NETWORK?.["smile-direct"]?.[0]?.PRODUCT ?? [];
              for (const p of products) {
                addRow(makeRow("clubkonnect", "Smile", "smile-direct", p?.PACKAGE_ID, p?.PACKAGE_NAME, p?.PACKAGE_AMOUNT, ""));
              }
            } catch (e: any) {
              ckErrors.push(`smile: ${e?.message ?? e}`);
            }
          })(),
          (async () => {
            try {
              const cat = await ckGetCached(ckRt, "/waec/packages");
              const list = Array.isArray(cat?.EXAM_TYPE) ? cat.EXAM_TYPE : [];
              for (const p of list) {
                addRow(makeRow("clubkonnect", "WAEC", "waec", p?.PRODUCT_CODE, p?.PRODUCT_DESCRIPTION, p?.PRODUCT_AMOUNT, ""));
              }
            } catch (e: any) {
              ckErrors.push(`waec: ${e?.message ?? e}`);
            }
          })(),
          (async () => {
            try {
              const cat = await ckGetCached(ckRt, "/jamb/packages");
              const list = Array.isArray(cat?.EXAM_TYPE) ? cat.EXAM_TYPE : [];
              for (const p of list) {
                addRow(makeRow("clubkonnect", "JAMB", "jamb", p?.PRODUCT_CODE, p?.PRODUCT_DESCRIPTION, p?.PRODUCT_AMOUNT, ""));
              }
            } catch (e: any) {
              ckErrors.push(`jamb: ${e?.message ?? e}`);
            }
          })(),
        ]);

        ckCount = fetchedRows.size - beforeCk;
        stats.clubkonnect = { environment: ckRt.environment, count: ckCount, errors: ckErrors };
      }

      // B) Sync VTPass catalog in parallel
      if ((targetProvider === "all" || targetProvider === "vtpass") && hasVtpassCreds(vtpRt, "GET")) {
        const vtpErrors: string[] = [];
        const beforeVtp = fetchedRows.size;
        const vtpTargets: Array<{ vtpassId: string; serviceType: string; serviceId: string }> = [
          { vtpassId: "mtn-data", serviceType: "Data", serviceId: "mtn" },
          { vtpassId: "airtel-data", serviceType: "Data", serviceId: "airtel" },
          { vtpassId: "glo-data", serviceType: "Data", serviceId: "glo" },
          { vtpassId: "glo-sme-data", serviceType: "Data", serviceId: "glo" },
          { vtpassId: "etisalat-data", serviceType: "Data", serviceId: "9mobile" },
          { vtpassId: "dstv", serviceType: "Cable TV", serviceId: "dstv" },
          { vtpassId: "gotv", serviceType: "Cable TV", serviceId: "gotv" },
          { vtpassId: "startimes", serviceType: "Cable TV", serviceId: "startimes" },
          { vtpassId: "smile-direct", serviceType: "Smile", serviceId: "smile-direct" },
          { vtpassId: "waec", serviceType: "WAEC", serviceId: "waec" },
          { vtpassId: "jamb", serviceType: "JAMB", serviceId: "jamb" },
        ];

        await Promise.all(
          vtpTargets.map(async (t) => {
            try {
              const res = await vtpassFetch(vtpRt, `/service-variations?serviceID=${encodeURIComponent(t.vtpassId)}`, {
                method: "GET",
                timeoutMs: 15000,
              });
              if (!res.ok) {
                vtpErrors.push(`${t.vtpassId}: HTTP ${res.status}`);
                return;
              }
              const content = res.data?.content ?? {};
              const variations = Array.isArray(content?.variations)
                ? content.variations
                : (Array.isArray(content?.varations) ? content.varations : []);
              for (const v of variations) {
                addRow(
                  makeRow(
                    "vtpass",
                    t.serviceType,
                    t.serviceId,
                    v?.variation_code,
                    v?.name,
                    v?.variation_amount,
                    t.vtpassId.includes("sme") ? "SME" : "",
                  ),
                );
              }
            } catch (e: any) {
              vtpErrors.push(`${t.vtpassId}: ${e?.message ?? e}`);
            }
          }),
        );

        const vtpCount = fetchedRows.size - beforeVtp;
        stats.vtpass = { environment: vtpRt.environment, count: vtpCount, errors: vtpErrors };
      }

      // C) Diff against existing DB rows so only real changes trigger Realtime events
      const { data: existingData } = await adminSupabase
        .from("provider_packages_cache")
        .select("id, provider_code, service_type, service_id, payload_hash, is_available");

      const existingMap = new Map<string, { id: string; provider_code: string; service_type: string; service_id: string; payload_hash: string; is_available: boolean }>();
      for (const ex of (existingData ?? [])) {
        existingMap.set(ex.id, ex);
      }

      const toUpsert: CacheRowInput[] = [];
      let added = 0;
      let updated = 0;

      for (const row of fetchedRows.values()) {
        const prev = existingMap.get(row.id);
        if (!prev) {
          toUpsert.push(row);
          added++;
        } else if (prev.payload_hash !== row.payload_hash || !prev.is_available) {
          toUpsert.push(row);
          updated++;
        }
      }

      const toDisableIds: string[] = [];
      for (const prev of existingMap.values()) {
        const bucketKey = `${prev.provider_code}|${prev.service_type}|${prev.service_id}`;
        if (succeededBuckets.has(bucketKey) && prev.is_available && !fetchedRows.has(prev.id)) {
          toDisableIds.push(prev.id);
        }
      }

      // Chunk writes cleanly
      for (let i = 0; i < toUpsert.length; i += 250) {
        const chunk = toUpsert.slice(i, i + 250);
        const { error: upErr } = await adminSupabase
          .from("provider_packages_cache")
          .upsert(chunk, { onConflict: "id" });
        if (upErr) {
          console.error("provider_packages_cache upsert error:", upErr);
        }
      }

      for (let i = 0; i < toDisableIds.length; i += 200) {
        const chunk = toDisableIds.slice(i, i + 200);
        await adminSupabase
          .from("provider_packages_cache")
          .update({ is_available: false, updated_at: nowIso })
          .in("id", chunk);
      }

      return jsonResp({
        code: "000",
        response_description: "CATALOG_SYNCED",
        synced_at: nowIso,
        total_fetched: fetchedRows.size,
        added,
        updated,
        removed: toDisableIds.length,
        providers: stats,
      });
    }

    // 1. Live provider catalogues ('service-variations?serviceID=...&provider=clubkonnect|vtpass')
    if (endpoint.includes("service-variations")) {
      const queryPart = endpoint.includes("?") ? endpoint.split("?")[1] : "";
      const params = new URLSearchParams(queryPart);
      const rawServiceID = String(params.get("serviceID") ?? body.serviceID ?? endpoint).toLowerCase();
      const explicitProvider = String(params.get("provider") ?? body.provider ?? "").toLowerCase();
      const preferVtpass = explicitProvider === "vtpass"
        ? true
        : (explicitProvider === "clubkonnect" ? false : useVtpass);

      if (preferVtpass && hasVtpassCreds(vtpRt, "GET")) {
        const vtpServiceId = normalizeVtpassServiceId(rawServiceID);
        const vtpRes = await vtpassFetch(vtpRt, `/service-variations?serviceID=${encodeURIComponent(vtpServiceId)}`, {
          method: "GET",
          timeoutMs: 15000,
        });
        if (!vtpRes.ok) {
          return jsonResp({
            code: "011",
            response_description: vtpRes.data?.response_description || `Unable to fetch VTPass variations for ${vtpServiceId}.`,
          });
        }
        const content = vtpRes.data?.content ?? {};
        const variations = Array.isArray(content?.variations)
          ? content.variations
          : (Array.isArray(content?.varations) ? content.varations : []);
        return jsonResp({
          code: "000",
          response_description: "SUCCESSFUL",
          content: {
            ServiceName: content?.ServiceName ?? vtpServiceId,
            serviceID: vtpServiceId,
            convinience_fee: content?.convinience_fee ?? "0 %",
            variations,
          },
        });
      }

      const credErr = ensureCkCreds();
      if (credErr) return credErr;

      if (rawServiceID.includes("smile")) {
        const smileCatalog = await ckGetCached(ckRt, "/smile/packages");
        const products = smileCatalog?.MOBILE_NETWORK?.["smile-direct"]?.[0]?.PRODUCT ?? [];
        const variations = products.map((p: any) => ({
          variation_code: String(p?.PACKAGE_ID ?? ""),
          name: String(p?.PACKAGE_NAME ?? ""),
          variation_amount: String(p?.PACKAGE_AMOUNT ?? "0"),
          fixedPrice: "Yes",
        }));
        return jsonResp({
          code: "000",
          response_description: "SUCCESSFUL",
          content: { ServiceName: "Smile Data", serviceID: "smile-direct", variations },
        });
      }

      if (rawServiceID.includes("dstv") || rawServiceID.includes("gotv") || rawServiceID.includes("startimes")) {
        const cableCatalog = await ckGetCached(ckRt, "/cabletv/packages");
        const variations = extractCableVariations(cableCatalog, rawServiceID);
        return jsonResp({
          code: "000",
          response_description: "SUCCESSFUL",
          content: { ServiceName: `${rawServiceID.toUpperCase()} Cable TV`, serviceID: rawServiceID, variations },
        });
      }

      if (rawServiceID.includes("waec")) {
        const waecCatalog = await ckGetCached(ckRt, "/waec/packages");
        const list = Array.isArray(waecCatalog?.EXAM_TYPE) ? waecCatalog.EXAM_TYPE : [];
        return jsonResp({
          code: "000",
          response_description: "SUCCESSFUL",
          content: {
            ServiceName: "WAEC e-PINs",
            serviceID: "waec",
            variations: list.map((p: any) => ({
              variation_code: String(p?.PRODUCT_CODE ?? ""),
              name: String(p?.PRODUCT_DESCRIPTION ?? ""),
              variation_amount: String(p?.PRODUCT_AMOUNT ?? "0"),
              fixedPrice: "Yes",
            })),
          },
        });
      }

      if (rawServiceID.includes("jamb")) {
        const jambCatalog = await ckGetCached(ckRt, "/jamb/packages");
        const list = Array.isArray(jambCatalog?.EXAM_TYPE) ? jambCatalog.EXAM_TYPE : [];
        return jsonResp({
          code: "000",
          response_description: "SUCCESSFUL",
          content: {
            ServiceName: "JAMB e-PINs",
            serviceID: "jamb",
            variations: list.map((p: any) => ({
              variation_code: String(p?.PRODUCT_CODE ?? ""),
              name: String(p?.PRODUCT_DESCRIPTION ?? ""),
              variation_amount: String(p?.PRODUCT_AMOUNT ?? "0"),
              fixedPrice: "Yes",
            })),
          },
        });
      }

      if (rawServiceID.includes("betting")) {
        const bettingCatalog = await ckGetCached(ckRt, "/betting/providers");
        const list = Array.isArray(bettingCatalog?.BETTING_COMPANY) ? bettingCatalog.BETTING_COMPANY : [];
        return jsonResp({
          code: "000",
          response_description: "SUCCESSFUL",
          content: {
            ServiceName: "Betting Providers",
            serviceID: "betting",
            variations: list.map((p: any) => ({
              variation_code: String(p?.PRODUCT_CODE ?? ""),
              name: String(p?.PRODUCT_NAME ?? ""),
              min_amount: p?.MINAMOUNT ?? 100,
              max_amount: p?.MAXAMOUNT ?? 50000,
              variation_amount: "0",
              fixedPrice: "No",
            })),
          },
        });
      }

      if (rawServiceID.includes("electricity") || rawServiceID === "discos") {
        const discoCatalog = await ckGetCached(ckRt, "/electricity/discos");
        return jsonResp({
          code: "000",
          response_description: "SUCCESSFUL",
          content: { ServiceName: "Electricity Discos", serviceID: "electricity", discos: discoCatalog?.ELECTRIC_COMPANY ?? {} },
        });
      }

      if (rawServiceID === "airtime" || rawServiceID === "airtime-networks") {
        const airtimeCatalog = await ckGetCached(ckRt, "/airtime/networks");
        return jsonResp({
          code: "000",
          response_description: "SUCCESSFUL",
          content: { ServiceName: "Airtime Networks", serviceID: "airtime", networks: airtimeCatalog?.MOBILE_NETWORK ?? [] },
        });
      }

      const networkKey = extractNetworkKey(rawServiceID);
      const dataCatalog = await ckGetCached(ckRt, "/databundle/plans");
      const variations = extractDataVariations(dataCatalog, networkKey);
      return jsonResp({
        code: "000",
        response_description: "SUCCESSFUL",
        content: {
          ServiceName: `${networkKey.toUpperCase()} Data`,
          serviceID: networkKey,
          convinience_fee: "0 %",
          variations,
        },
      });
    }

    // 2. Admin-only master wallet balance (supports active provider or explicit body.provider)
    if (endpoint === "balance") {
      if (!isServiceRole) {
        const { data: isAdmin } = await adminSupabase.rpc("is_admin", { user_id: authUser!.id });
        if (!isAdmin) {
          return jsonResp({ error: "Forbidden: Admin access required" }, 403);
        }
      }

      const requestedProvider = cleanStringField(body.provider).toLowerCase();
      const targetVtpass = requestedProvider ? requestedProvider === "vtpass" : useVtpass;

      if (targetVtpass) {
        const credErr = ensureVtpCreds("GET");
        if (credErr) return credErr;

        const vtpRes = await vtpassFetch(vtpRt, "/balance", { method: "GET", timeoutMs: 15000 });
        // VTPass docs: { "code": 1, "contents": { "balance": 1081.82 } }
        const bal = vtpRes.data?.contents?.balance ?? vtpRes.data?.content?.balance;
        if (!vtpRes.ok || bal == null) {
          return jsonResp({
            code: "016",
            response_description: vtpRes.data?.response_description || "Unable to fetch VTPass wallet balance.",
          }, vtpRes.status >= 400 ? vtpRes.status : 502);
        }
        return jsonResp({
          code: "000",
          response_description: "SUCCESSFUL",
          content: {
            provider: "vtpass",
            environment: vtpRt.environment,
            balance: Number(bal) || 0,
            currency: "NGN",
          },
        });
      }

      const credErr = ensureCkCreds();
      if (credErr) return credErr;

      const ckRes = await ckFetch(ckRt, "/wallet", { method: "GET", timeoutMs: 15000 });
      if (!ckRes.ok || ckRes.data?.status !== "WALLET_SUCCESS") {
        return jsonResp({
          code: "016",
          response_description: ckRes.data?.message || "Unable to fetch ClubKonnect wallet balance.",
        }, ckRes.status >= 400 ? ckRes.status : 502);
      }

      const rawBal = String(ckRes.data?.balance ?? "0").replace(/,/g, "");
      return jsonResp({
        code: "000",
        response_description: "SUCCESSFUL",
        content: {
          provider: "clubkonnect",
          environment: ckRt.environment,
          balance: parseFloat(rawBal) || 0,
          currency: ckRes.data?.currency ?? "NGN",
          member_id: ckRes.data?.id ?? "",
          date: ckRes.data?.date ?? "",
        },
      });
    }

    // 3. Read-only merchant verification
    if (endpoint === "merchant-verify" && body.serviceID) {
      const rawServiceID = String(body.serviceID).toLowerCase();
      const billersCode = cleanStringField(body.billersCode);
      if (!billersCode) {
        return jsonResp({ code: "011", response_description: "Account/meter/smartcard number is required." });
      }

      if (useVtpass && !isBettingService(rawServiceID)) {
        const credErr = ensureVtpCreds("POST");
        if (credErr) return credErr;

        const vtpServiceId = normalizeVtpassServiceId(rawServiceID);
        const verifyPayload: Record<string, unknown> = {
          billersCode,
          serviceID: vtpServiceId,
        };
        if (vtpServiceId.includes("electric")) {
          verifyPayload.type = String(body.type ?? "prepaid").toLowerCase() === "postpaid" ? "postpaid" : "prepaid";
        } else if (vtpServiceId === "jamb" && body.variation_code) {
          verifyPayload.type = cleanStringField(body.variation_code);
        }

        const vtpRes = await vtpassFetch(vtpRt, "/merchant-verify", {
          method: "POST",
          body: verifyPayload,
          timeoutMs: 20000,
        });
        const content = vtpRes.data?.content ?? {};
        const customerName = String(content?.Customer_Name ?? "").trim();
        const isInvalid = !vtpRes.ok || vtpRes.data?.code !== "000" || content?.WrongBillersCode === true || Boolean(content?.error) || !customerName;

        if (!isInvalid) {
          return jsonResp({
            code: "000",
            response_description: "SUCCESSFUL",
            content: {
              Customer_Name: customerName,
              Customer_Address: String(content?.Address ?? ""),
              Current_Plan: String(content?.Current_Bouquet ?? ""),
              Can_Vend: String(content?.Can_Vend ?? ""),
            },
          });
        }
        return jsonResp({
          code: "011",
          response_description: String(content?.error ?? vtpRes.data?.response_description ?? "Verification failed."),
        });
      }

      const credErr = ensureCkCreds();
      if (credErr) return credErr;

      let verifyPath = "";
      let verifyBody: Record<string, string> = {};

      if (rawServiceID.includes("dstv") || rawServiceID.includes("gotv") || rawServiceID.includes("startimes")) {
        const cableTv = await resolveCableProviderId(ckRt, rawServiceID);
        verifyPath = "/verify/cabletv";
        verifyBody = { CableTV: cableTv, SmartCardNo: billersCode };
      } else if (isBettingService(rawServiceID)) {
        const bettingCompany = await resolveBettingCompanyCode(ckRt, rawServiceID);
        verifyPath = "/verify/betting";
        verifyBody = { BettingCompany: bettingCompany, CustomerID: billersCode };
      } else if (rawServiceID.includes("smile")) {
        verifyPath = "/verify/smile";
        verifyBody = { MobileNetwork: "smile-direct", MobileNumber: billersCode };
      } else if (rawServiceID.includes("jamb")) {
        let examType = cleanStringField(body.variation_code);
        if (!examType) {
          const jambCat = await ckGetCached(ckRt, "/jamb/packages");
          const first = Array.isArray(jambCat?.EXAM_TYPE) ? jambCat.EXAM_TYPE[0] : null;
          examType = String(first?.PRODUCT_CODE ?? "jamb");
        }
        verifyPath = "/verify/jamb";
        verifyBody = { ExamType: examType, ProfileID: billersCode };
      } else {
        const { electricCompany, meterTypeId } = await resolveElectricitySelection(
          ckRt,
          rawServiceID,
          String(body.type ?? "prepaid"),
        );
        verifyPath = "/verify/electricity";
        verifyBody = { ElectricCompany: electricCompany, MeterNo: billersCode, MeterType: meterTypeId };
      }

      const ckRes = await ckFetch(ckRt, verifyPath, { method: "POST", body: verifyBody, timeoutMs: 20000 });
      const status = String(ckRes.data?.status ?? "").toUpperCase();
      const isValid = ckRes.ok && status === "VERIFIED" && ckRes.data?.valid === true;

      if (isValid) {
        return jsonResp({
          code: "000",
          response_description: "SUCCESSFUL",
          content: {
            Customer_Name: String(ckRes.data?.customer_name ?? ""),
            Validation_Reference: String(ckRes.data?.validation_reference ?? ""),
            Customer_Address: String(ckRes.data?.address ?? ""),
            Current_Plan: String(ckRes.data?.current_plan ?? ""),
          },
        });
      }

      return jsonResp({
        code: ckRes.status === 504 ? "035" : "011",
        response_description: ckRes.data?.message || (ckRes.status === 504 ? "Verification timed out. Please try again." : "Validation failed. Please check the number."),
      });
    }

    // 4. Purchase execution ('pay') with server-side multi-provider gate & anti-fraud freeze check
    if (endpoint === "pay" && body.serviceID) {
      const targetUserId = isServiceRole ? cleanStringField(body.user_id) : authUser!.id;
      if (!targetUserId) {
        return jsonResp({
          code: "400",
          response_description: "Target user_id is required for internal service execution.",
        }, 400);
      }
      const { data: userProfile } = await adminSupabase
        .from("profiles")
        .select("account_status")
        .eq("id", targetUserId)
        .maybeSingle();

      if (userProfile && ["frozen", "restricted", "under_review"].includes(userProfile.account_status)) {
        return jsonResp({
          code: "403",
          response_description: "Account is temporarily restricted for security review.",
        }, 403);
      }

      if (!routing.activeProvider) {
        return jsonResp({
          code: "018",
          response_description: "Utility vending is temporarily disabled by administrator.",
          content: { transactions: { status: "failed" } },
        });
      }

      const rawServiceID = String(body.serviceID).toLowerCase();
      const billersCode = cleanStringField(body.billersCode);
      const phone = cleanStringField(body.phone) || billersCode;
      const variationCode = cleanStringField(body.variation_code);
      const amount = formatAmount(body.amount);
      const activeProviderCode = useVtpass ? "vtpass" : "clubkonnect";
      const activeProviderLabel = useVtpass ? "VTPass" : "ClubKonnect";

      // Authoritative requestId generated/sanitized BEFORE pre-vend debit
      const requestId = useVtpass
        ? ensureVtpassRequestId(body.request_id)
        : sanitizeRequestId(body.request_id);

      // Classify service for server-side price lookup & atomic wallet debit
      const classifyPayService = (sid: string): {
        serviceType: string;
        serviceId: string;
        isVariable: boolean;
        displayTitle: string;
      } => {
        if (sid.includes("smile")) {
          return { serviceType: "Smile", serviceId: "smile-direct", isVariable: false, displayTitle: "Smile Data" };
        }
        if (sid.includes("dstv") || sid.includes("gotv") || sid.includes("startimes")) {
          const id = sid.includes("gotv") ? "gotv" : (sid.includes("startimes") ? "startimes" : "dstv");
          return { serviceType: "Cable TV", serviceId: id, isVariable: false, displayTitle: `${id.toUpperCase()} Subscription` };
        }
        if (sid.includes("waec")) {
          return { serviceType: "WAEC", serviceId: "waec", isVariable: false, displayTitle: "WAEC e-PIN" };
        }
        if (sid.includes("jamb")) {
          return { serviceType: "JAMB", serviceId: "jamb", isVariable: false, displayTitle: "JAMB e-PIN" };
        }
        if (sid.includes("electric")) {
          return { serviceType: "Electricity", serviceId: sid, isVariable: true, displayTitle: "Electricity Bill" };
        }
        if (isBettingService(sid)) {
          return { serviceType: "Betting", serviceId: sid, isVariable: true, displayTitle: "Betting Funding" };
        }
        if (sid.includes("data") || sid.includes("direct") || sid.includes("sme")) {
          const net = extractNetworkKey(sid);
          return { serviceType: "Data", serviceId: net, isVariable: false, displayTitle: `${net.toUpperCase()} Data` };
        }
        const net = extractNetworkKey(sid);
        return { serviceType: "Airtime", serviceId: net, isVariable: true, displayTitle: `${net.toUpperCase()} Airtime` };
      };

      const svcMeta = classifyPayService(rawServiceID);
      let serverDebitTxId: string | null = null;
      let authoritativeBaseCost = 0;
      let authoritativeTotalAmount = 0;

      // CRITICAL SECURITY FIX: Every user-initiated (non-service-role) vend MUST verify price
      // and debit wallet/budget atomically server-side BEFORE dispatching to ClubKonnect/VTPass.
      if (!isServiceRole) {
        let baseCost = 0;
        const quantityNum = Math.max(1, Math.min(100, Math.floor(Number(body.quantity) || 1)));
        if (svcMeta.isVariable) {
          const parsedAmt = Number(amount);
          const minAmt = svcMeta.serviceType === "Electricity" ? 1000 : (svcMeta.serviceType === "Betting" ? 100 : 50);
          if (!Number.isFinite(parsedAmt) || parsedAmt < minAmt || parsedAmt > 500000) {
            return jsonResp({
              code: "011",
              response_description: `Amount must be between ₦${minAmt} and ₦500,000 for ${svcMeta.serviceType}.`,
              content: { transactions: { status: "failed" } },
            }, 400);
          }
          baseCost = Math.round(parsedAmt * 100) / 100;
        } else {
          if (!variationCode) {
            return jsonResp({
              code: "011",
              response_description: "A valid package variation_code is required.",
              content: { transactions: { status: "failed" } },
            }, 400);
          }
          const { data: pkgRow } = await adminSupabase
            .from("provider_packages_cache")
            .select("base_amount, package_name")
            .eq("provider_code", activeProviderCode)
            .ilike("service_type", svcMeta.serviceType)
            .eq("service_id", svcMeta.serviceId)
            .eq("package_code", variationCode)
            .maybeSingle();

          const cachedBase = Number(pkgRow?.base_amount);
          if (!Number.isFinite(cachedBase) || cachedBase <= 0) {
            return jsonResp({
              code: "011",
              response_description: "Selected package price could not be verified. Please refresh plans and try again.",
              content: { transactions: { status: "failed" } },
            }, 400);
          }
          baseCost = Math.round(cachedBase * quantityNum * 100) / 100;
        }

        // Compute authoritative markup from active package_pricing_rules
        const { data: ruleRows } = await adminSupabase
          .from("package_pricing_rules")
          .select("provider_code, service_id, package_code, markup_type, markup_value")
          .eq("is_active", true)
          .ilike("service_type", svcMeta.serviceType);

        let bestRule: any = null;
        let bestScore = -1;
        for (const r of (Array.isArray(ruleRows) ? ruleRows : [])) {
          const rp = String(r.provider_code ?? "*").toLowerCase();
          const rs = String(r.service_id ?? "*").toLowerCase();
          const rk = String(r.package_code ?? "*").trim();
          if (rp !== "*" && rp !== activeProviderCode) continue;
          if (rs !== "*" && rs !== svcMeta.serviceId.toLowerCase()) continue;
          if (rk !== "*" && rk !== (variationCode || "*")) continue;
          const score = (rp === activeProviderCode ? 4 : 0) +
            (rs === svcMeta.serviceId.toLowerCase() && rs !== "*" ? 2 : 0) +
            (rk === variationCode && rk !== "*" ? 1 : 0);
          if (score > bestScore) {
            bestScore = score;
            bestRule = r;
          }
        }
        let markupAmt = 0;
        if (bestRule) {
          const mv = Number(bestRule.markup_value) || 0;
          if (mv > 0) {
            markupAmt = bestRule.markup_type === "percentage"
              ? Math.round(baseCost * mv) / 100
              : Math.round(mv * quantityNum * 100) / 100;
          }
        }
        authoritativeBaseCost = baseCost;
        authoritativeTotalAmount = Math.round((baseCost + markupAmt) * 100) / 100;

        const budgetId = cleanStringField(body.budget_id);
        const cashbackReq = Math.max(0, Number(body.cashback_applied) || 0);
        const billDetails = `${billersCode || phone}${variationCode ? ` • ${variationCode}` : ""}`;

        const debitRpc = budgetId
          ? await adminSupabase.rpc("server_debit_budget_for_bill", {
            p_user_id: targetUserId,
            p_budget_id: budgetId,
            p_amount: authoritativeTotalAmount,
            p_base_amount: authoritativeBaseCost,
            p_service_name: svcMeta.displayTitle,
            p_bill_details: `Budget Vending: ${billDetails}`,
            p_gateway: activeProviderLabel,
            p_reference: requestId,
          })
          : await adminSupabase.rpc("server_debit_and_log_bill", {
            p_user_id: targetUserId,
            p_amount: authoritativeTotalAmount,
            p_base_amount: authoritativeBaseCost,
            p_service_name: svcMeta.displayTitle,
            p_bill_details: billDetails,
            p_gateway: activeProviderLabel,
            p_reference: requestId,
            p_cashback_applied: cashbackReq,
            p_service_type: svcMeta.serviceType,
            p_provider_name: svcMeta.serviceId,
            p_package_code: variationCode || null,
          });

        if (debitRpc.error || debitRpc.data?.success !== true) {
          const msg = debitRpc.data?.message || debitRpc.error?.message || "Insufficient balance to complete this purchase.";
          return jsonResp({
            code: "018",
            response_description: msg,
            content: { transactions: { status: "failed" } },
          }, 400);
        }
        serverDebitTxId = String(debitRpc.data?.transaction_id ?? "");
      }

      const budgetIdForDebit = cleanStringField(body.budget_id) || null;
      const finalizeOrRefundServerDebit = async (
        parsed: { outcome: "delivered" | "pending" | "failed"; description: string; orderId: string; token: string | null },
      ): Promise<{ cashbackEarned: number; autoRefunded: boolean }> => {
        if (!serverDebitTxId) return { cashbackEarned: 0, autoRefunded: false };
        try {
          if (parsed.outcome === "delivered") {
            const fin = await adminSupabase.rpc("server_finalize_bill", {
              p_transaction_id: serverDebitTxId,
              p_vendor_reference: parsed.orderId || requestId,
              p_gateway: activeProviderLabel,
              p_service_type: svcMeta.serviceType,
              p_provider_name: svcMeta.serviceId,
              p_package_code: variationCode || null,
              p_base_amount: authoritativeBaseCost,
              p_token: parsed.token,
            });
            return { cashbackEarned: Number(fin.data?.cashback_earned ?? 0) || 0, autoRefunded: false };
          }
          if (parsed.outcome === "failed") {
            await adminSupabase.rpc("server_refund_failed_bill", {
              p_transaction_id: serverDebitTxId,
              p_reason: parsed.description,
              p_budget_id: budgetIdForDebit,
            });
            return { cashbackEarned: 0, autoRefunded: true };
          }
          // Pending: store provider orderId in vendor_reference so requery & legacy idempotency match
          if (parsed.orderId && parsed.orderId !== requestId) {
            await adminSupabase
              .from("transactions")
              .update({ vendor_reference: parsed.orderId })
              .eq("id", serverDebitTxId);
          }
          return { cashbackEarned: 0, autoRefunded: false };
        } catch (err) {
          console.error("Post-vend ledger finalize/refund error:", err);
          return { cashbackEarned: 0, autoRefunded: false };
        }
      };

      // Route to VTPass when admin toggles VTPass as active primary vending gateway
      if (useVtpass) {
        const credErr = ensureVtpCreds("POST");
        if (credErr) {
          await finalizeOrRefundServerDebit({ outcome: "failed", description: "VTPass credentials unavailable.", orderId: "", token: null });
          return credErr;
        }

        const vtpServiceId = normalizeVtpassServiceId(rawServiceID);
        const vtpBody: Record<string, unknown> = {
          request_id: requestId,
          serviceID: vtpServiceId,
          phone,
        };
        if (amount) vtpBody.amount = Number(amount);
        if (billersCode && !["mtn", "glo", "airtel", "etisalat"].includes(vtpServiceId)) {
          vtpBody.billersCode = billersCode;
        }
        if (variationCode) {
          vtpBody.variation_code = variationCode;
        }
        if (vtpServiceId === "dstv" || vtpServiceId === "gotv") {
          vtpBody.subscription_type = cleanStringField(body.subscription_type) || "change";
        }
        if (body.quantity != null) {
          vtpBody.quantity = Number(body.quantity) || 1;
        }

        console.log(`Submitting VTPass order: serviceID=${vtpServiceId}, env=${vtpRt.environment}, requestId=${requestId}`);
        const vtpRes = await vtpassFetch(vtpRt, "/pay", { method: "POST", body: vtpBody, timeoutMs: 25000 });
        const parsed = parseVtpassOrderOutcome(vtpRes.ok, vtpRes.status, vtpRes.data, requestId);
        const post = await finalizeOrRefundServerDebit(parsed);

        return jsonResp({
          code: parsed.code,
          response_description: parsed.description,
          server_debited: Boolean(serverDebitTxId),
          auto_refunded: post.autoRefunded,
          cashback_earned: post.cashbackEarned,
          content: {
            transactions: {
              status: parsed.outcome,
              transactionId: parsed.orderId,
              requestId,
              dbTransactionId: serverDebitTxId,
              provider: "vtpass",
              carddetails: parsed.carddetails,
              token: parsed.token,
            },
          },
        });
      }

      // Default / Primary: ClubKonnect REST API v1
      const credErr = ensureCkCreds();
      if (credErr) {
        await finalizeOrRefundServerDebit({ outcome: "failed", description: "ClubKonnect credentials unavailable.", orderId: "", token: null });
        return credErr;
      }

      const memo = cleanStringField(body.memo);
      let orderPath = "";
      let orderBody: Record<string, string> = {};

      if (rawServiceID.includes("databundle-epin") || rawServiceID.includes("data-epin")) {
        const netId = await resolveMobileNetworkId(ckRt, rawServiceID, "/databundle/networks");
        orderPath = "/orders/databundle-epin";
        orderBody = {
          MobileNetwork: netId,
          DataPlan: variationCode,
          Quantity: cleanStringField(body.quantity) || "1",
          RequestID: requestId,
        };
      } else if (rawServiceID.includes("epin")) {
        const netId = await resolveMobileNetworkId(ckRt, rawServiceID, "/airtime/networks");
        orderPath = "/orders/epin";
        orderBody = {
          MobileNetwork: netId,
          Value: amount,
          Quantity: cleanStringField(body.quantity) || "1",
          RequestID: requestId,
        };
      } else if (rawServiceID.includes("smile")) {
        orderPath = "/orders/smile";
        orderBody = {
          MobileNetwork: "smile-direct",
          DataPlan: variationCode,
          MobileNumber: billersCode,
          RequestID: requestId,
        };
      } else if (rawServiceID.includes("data") || rawServiceID.includes("direct") || rawServiceID.includes("sme")) {
        const netId = await resolveMobileNetworkId(ckRt, rawServiceID, "/databundle/networks");
        orderPath = "/orders/databundle";
        orderBody = {
          MobileNetwork: netId,
          DataPlan: variationCode,
          MobileNumber: billersCode,
          RequestID: requestId,
        };
      } else if (rawServiceID.includes("dstv") || rawServiceID.includes("gotv") || rawServiceID.includes("startimes")) {
        const cableTv = await resolveCableProviderId(ckRt, rawServiceID);
        orderPath = "/orders/cabletv";
        orderBody = {
          CableTV: cableTv,
          Package: variationCode,
          SmartCardNo: billersCode,
          MobileNumber: phone,
          RequestID: requestId,
        };
      } else if (rawServiceID.includes("electric")) {
        const meterType = (variationCode === "postpaid" || String(body.type ?? "").toLowerCase() === "postpaid")
          ? "postpaid"
          : "prepaid";
        const { electricCompany, meterTypeId } = await resolveElectricitySelection(ckRt, rawServiceID, meterType);
        if (!amount) {
          return jsonResp({
            code: "011",
            response_description: "A valid positive amount is required.",
            content: { transactions: { status: "failed" } },
          });
        }
        orderPath = "/orders/electricity";
        orderBody = {
          ElectricCompany: electricCompany,
          MeterNo: billersCode,
          MeterType: meterTypeId,
          PhoneNo: phone,
          Amount: amount,
          RequestID: requestId,
        };
      } else if (isBettingService(rawServiceID)) {
        const bettingCompany = await resolveBettingCompanyCode(ckRt, rawServiceID);
        if (!amount) {
          return jsonResp({
            code: "011",
            response_description: "A valid positive amount is required.",
            content: { transactions: { status: "failed" } },
          });
        }
        orderPath = "/orders/betting";
        orderBody = {
          BettingCompany: bettingCompany,
          CustomerID: billersCode,
          Amount: amount,
          RequestID: requestId,
        };
      } else if (rawServiceID.includes("waec")) {
        orderPath = "/orders/waec";
        orderBody = {
          ExamType: variationCode,
          PhoneNo: phone,
          RequestID: requestId,
        };
      } else if (rawServiceID.includes("jamb")) {
        orderPath = "/orders/jamb";
        orderBody = {
          ExamType: variationCode,
          ProfileID: billersCode,
          PhoneNo: phone,
          RequestID: requestId,
        };
      } else {
        const netId = await resolveMobileNetworkId(ckRt, rawServiceID, "/airtime/networks");
        if (!amount) {
          return jsonResp({
            code: "011",
            response_description: "A valid positive amount is required.",
            content: { transactions: { status: "failed" } },
          });
        }
        orderPath = "/orders/airtime";
        orderBody = {
          MobileNetwork: netId,
          Amount: amount,
          MobileNumber: billersCode,
          RequestID: requestId,
        };
      }

      if (memo) orderBody.Memo = memo.slice(0, 200);

      const skipCkV1Databundle = orderPath === "/orders/databundle" && ckRt.environment === "live";
      console.log(`Submitting ClubKonnect order: path=${orderPath}, env=${ckRt.environment}, requestId=${requestId}, legacyDirect=${skipCkV1Databundle}`);
      let ckRes: { ok: boolean; status: number; data: any; requestRef: string | null; timedOut: boolean } = skipCkV1Databundle
        ? { ok: false, status: 401, data: { raw_error: "Access is Denied." }, requestRef: null, timedOut: false }
        : await ckFetch(ckRt, orderPath, { method: "POST", body: orderBody, timeoutMs: REQUEST_TIMEOUT_MS });
      if (!skipCkV1Databundle) {
        console.log(`ClubKonnect order result: http=${ckRes.status}, status=${ckRes.data?.status ?? ""}, orderid=${ckRes.data?.orderid ?? ""}, msg=${String(ckRes.data?.message ?? ckRes.data?.error ?? ckRes.data?.raw_error ?? "").slice(0, 140)}, reqRef=${ckRes.requestRef ?? ""}`);
      }

      // Live api.nellobytesystems.com/v1/orders/databundle currently returns IIS 401 HTML
      // ("Access is Denied."), so go straight to official APIDatabundleV1.asp (saving ~2s per purchase).
      const isCkDatabundle401Html =
        orderPath === "/orders/databundle" &&
        ckRt.environment === "live" &&
        ckRes.status === 401 &&
        String(ckRes.data?.raw_error ?? "").toLowerCase().includes("access is denied");

      if (isCkDatabundle401Html) {
        const legacyParams = new URLSearchParams({
          UserID: ckRt.userId,
          APIKey: ckRt.apiKey,
          MobileNetwork: orderBody.MobileNetwork ?? "",
          DataPlan: orderBody.DataPlan ?? "",
          MobileNumber: orderBody.MobileNumber ?? "",
          RequestID: requestId,
        });
        if (CALLBACK_SECRET && SUPABASE_URL) {
          legacyParams.set("CallBackURL", `${SUPABASE_URL}/functions/v1/vtpass?token=${encodeURIComponent(CALLBACK_SECRET)}`);
        }
        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), 22000);
        try {
          console.log(`Using official APIDatabundleV1.asp for live databundle requestId=${requestId}`);
          const legRes = await fetch(`https://www.nellobytesystems.com/APIDatabundleV1.asp?${legacyParams.toString()}`, {
            method: "GET",
            headers: { Accept: "application/json" },
            signal: controller.signal,
          });
          const legText = await legRes.text();
          let legParsed: any = {};
          if (legText) {
            try {
              legParsed = JSON.parse(legText);
            } catch {
              legParsed = { raw_error: legText.slice(0, 180) };
            }
          }
          ckRes = {
            ok: legRes.ok,
            status: legRes.status,
            data: legParsed,
            requestRef: legRes.headers.get("x-request-reference"),
            timedOut: false,
          };
          console.log(`ClubKonnect legacy databundle result: http=${ckRes.status}, status=${ckRes.data?.status ?? ""}, orderid=${ckRes.data?.orderid ?? ""}, msg=${String(ckRes.data?.message ?? ckRes.data?.error ?? ckRes.data?.raw_error ?? "").slice(0, 140)}`);
        } catch (legErr: any) {
          const timedOut = legErr?.name === "AbortError";
          ckRes = {
            ok: false,
            status: timedOut ? 504 : 503,
            data: { status: timedOut ? "TIMEOUT" : "NETWORK_ERROR", message: timedOut ? "Data provider request timed out" : "Unable to reach data provider" },
            requestRef: null,
            timedOut,
          };
        } finally {
          clearTimeout(timer);
        }
      }

      let parsed = parseOrderOutcome(ckRes.ok, ckRes.status, ckRes.data, requestId);
      let usedProvider = "clubkonnect";
      let failoverFrom: string | null = null;

      // Automatic ClubKonnect -> VTPass failover on definitive upstream HTTP 503 outage
      // (zero double-order risk because IIS 503 occurs before ClubKonnect accepts the order).
      if (parsed.code === "SERVICE_UNAVAILABLE" && hasVtpassCreds(vtpRt, "POST")) {
        console.warn(`ClubKonnect 503 outage for requestId=${requestId}; failing over to VTPass.`);
        const vtpServiceId = normalizeVtpassServiceId(rawServiceID);
        const vtpRequestId = ensureVtpassRequestId(requestId);
        const vtpBody: Record<string, unknown> = {
          request_id: vtpRequestId,
          serviceID: vtpServiceId,
          phone,
        };
        if (amount) vtpBody.amount = Number(amount);
        if (billersCode && !["mtn", "glo", "airtel", "etisalat"].includes(vtpServiceId)) {
          vtpBody.billersCode = billersCode;
        }
        if (variationCode) vtpBody.variation_code = variationCode;
        if (vtpServiceId === "dstv" || vtpServiceId === "gotv") {
          vtpBody.subscription_type = cleanStringField(body.subscription_type) || "change";
        }
        if (body.quantity != null) vtpBody.quantity = Number(body.quantity) || 1;

        const vtpRes = await vtpassFetch(vtpRt, "/pay", { method: "POST", body: vtpBody, timeoutMs: 25000 });
        parsed = parseVtpassOrderOutcome(vtpRes.ok, vtpRes.status, vtpRes.data, vtpRequestId);
        usedProvider = "vtpass";
        failoverFrom = "clubkonnect";
        if (serverDebitTxId) {
          await adminSupabase
            .from("transactions")
            .update({ provider: "VTPass" })
            .eq("id", serverDebitTxId);
        }
      }

      const post = await finalizeOrRefundServerDebit(parsed);

      return jsonResp({
        code: parsed.code,
        response_description: parsed.description,
        server_debited: Boolean(serverDebitTxId),
        auto_refunded: post.autoRefunded,
        cashback_earned: post.cashbackEarned,
        failover_from: failoverFrom,
        content: {
          transactions: {
            status: parsed.outcome,
            transactionId: parsed.orderId,
            requestId,
            dbTransactionId: serverDebitTxId,
            provider: usedProvider,
            carddetails: parsed.carddetails,
            token: parsed.token,
            wallet_before: usedProvider === "clubkonnect" ? (ckRes.data?.wallet_before ?? null) : null,
            wallet_after: usedProvider === "clubkonnect" ? (ckRes.data?.wallet_after ?? null) : null,
            detailsstatus: usedProvider === "clubkonnect" ? (ckRes.data?.detailsstatus ?? null) : null,
          },
        },
      });
    }

    // 5a. Admin-only manual patch for stuck transactions
    if (endpoint === "patch-transaction") {
      if (!isServiceRole) {
        const { data: isAdmin } = await adminSupabase.rpc("is_admin", { user_id: authUser!.id });
        if (!isAdmin) {
          return jsonResp({ error: "Forbidden: Admin access required" }, 403);
        }
      }

      const { transaction_id, vendor_reference, status, subtitle, new_vendor_reference } = body;
      if (!transaction_id && !vendor_reference) {
        return jsonResp({ error: "Either transaction_id or vendor_reference is required" }, 400);
      }

      const updateData: Record<string, any> = {};
      if (status) updateData.status = status;
      if (subtitle) updateData.subtitle = subtitle;
      if (new_vendor_reference) {
        updateData.vendor_reference = new_vendor_reference;
      } else if (transaction_id && vendor_reference) {
        updateData.vendor_reference = vendor_reference;
      }

      let query = adminSupabase.from("transactions").update(updateData);
      query = transaction_id ? query.eq("id", transaction_id) : query.eq("vendor_reference", vendor_reference);

      const { data: updatedRows, error: patchErr } = await query.select("id, profile_id, title, amount, status, vendor_reference");
      if (patchErr) {
        console.error("Patch transaction error:", patchErr);
        return jsonResp({ error: patchErr.message }, 500);
      }
      return jsonResp({ success: true, updated: updatedRows });
    }

    // 5b. Requery transaction status (routes to the tx's original provider or active provider)
    if (endpoint === "requery" && body.vendor_reference) {
      const vendorReference = cleanStringField(body.vendor_reference);
      const { data: isSupportStaff } = isServiceRole
        ? { data: true }
        : await adminSupabase.rpc("is_support", { user_id: authUser!.id });

      const { data: tx } = await adminSupabase
        .from("transactions")
        .select("id, profile_id, title, amount, status, provider, vendor_reference")
        .eq("vendor_reference", vendorReference)
        .maybeSingle();

      if (!isServiceRole && tx && tx.profile_id !== authUser!.id && !isSupportStaff) {
        return jsonResp({ error: "Forbidden: You do not own this transaction" }, 403);
      }
      if (!tx && !isSupportStaff) {
        return jsonResp({ error: "Transaction not found" }, 404);
      }

      const txProvider = String(tx?.provider ?? "").toLowerCase();
      const requeryVtpass = txProvider.includes("vtpass")
        ? true
        : (txProvider.includes("clubkonnect") ? false : useVtpass);

      if (requeryVtpass) {
        const credErr = ensureVtpCreds("POST");
        if (credErr) return credErr;

        const qRes = await vtpassFetch(vtpRt, "/requery", {
          method: "POST",
          body: { request_id: vendorReference },
          timeoutMs: 6500,
        });
        const parsed = parseVtpassOrderOutcome(qRes.ok, qRes.status, qRes.data, vendorReference);
        const finalStatus = parsed.outcome === "delivered"
          ? "success"
          : (parsed.outcome === "failed" ? "failed" : "pending");

        if (tx && finalStatus !== "pending") {
          await applyTxUpdate(
            adminSupabase,
            tx,
            finalStatus,
            parsed.description,
            parsed.token,
            "VTPass requery",
            parsed.orderId || vendorReference,
          );
        }
        return jsonResp({
          status: finalStatus,
          remark: parsed.description,
          token: parsed.token,
          orderid: parsed.orderId || null,
          carddetails: parsed.carddetails,
        });
      }

      const credErr = ensureCkCreds();
      if (credErr) return credErr;

      const qRes = await queryCkOrder(ckRt, vendorReference);
      const parsed = parseOrderOutcome(qRes.ok, qRes.status, qRes.data, vendorReference);

      const finalStatus = parsed.outcome === "delivered"
        ? "success"
        : (parsed.outcome === "failed" ? "failed" : "pending");

      if (tx && finalStatus !== "pending") {
        await applyTxUpdate(
          adminSupabase,
          tx,
          finalStatus,
          parsed.description,
          parsed.token,
          "manual requery",
          parsed.orderId || vendorReference,
        );
      }

      return jsonResp({
        status: finalStatus,
        remark: parsed.description,
        token: parsed.token,
        orderid: parsed.orderId || null,
        detailsstatus: qRes.data?.detailsstatus ?? null,
        carddetails: parsed.carddetails,
      });
    }

    return jsonResp({ code: "400", response_description: `Unsupported API endpoint routing: ${endpoint}` }, 400);
  } catch (error: any) {
    console.error("Edge Function Exception:", error?.message ?? error);
    return jsonResp({
      code: "500",
      response_description: error?.message ?? "Internal server error",
      error: error?.message ?? "Internal server error",
    }, 500);
  }
});
