// VTPass REST API adapter built from official VTPass documentation
// Supports Live (https://vtpass.com/api) & Sandbox (https://sandbox.vtpass.com/api)

export interface VtpassRuntime {
  baseUrl: string;
  apiKey: string;
  publicKey: string;
  secretKey: string;
  environment: "live" | "sandbox";
}

const VTPASS_LIVE_BASE = "https://vtpass.com/api";
const VTPASS_SANDBOX_BASE = "https://sandbox.vtpass.com/api";
const REQUEST_TIMEOUT_MS = 25000;

export function getVtpassRuntime(environment: string): VtpassRuntime {
  const env = environment === "sandbox" ? "sandbox" : "live";
  if (env === "sandbox") {
    return {
      baseUrl: VTPASS_SANDBOX_BASE,
      apiKey: Deno.env.get("VTPASS_SANDBOX_API_KEY") || Deno.env.get("VTPASS_API_KEY") || "",
      publicKey: Deno.env.get("VTPASS_SANDBOX_PUBLIC_KEY") || Deno.env.get("VTPASS_PUBLIC_KEY") || "",
      secretKey: Deno.env.get("VTPASS_SANDBOX_SECRET_KEY") || Deno.env.get("VTPASS_SECRET_KEY") || "",
      environment: "sandbox",
    };
  }
  return {
    baseUrl: VTPASS_LIVE_BASE,
    apiKey: Deno.env.get("VTPASS_API_KEY") || "",
    publicKey: Deno.env.get("VTPASS_PUBLIC_KEY") || "",
    secretKey: Deno.env.get("VTPASS_SECRET_KEY") || "",
    environment: "live",
  };
}

export function hasVtpassCreds(rt: VtpassRuntime, method: "GET" | "POST"): boolean {
  return Boolean(rt.apiKey && (method === "GET" ? rt.publicKey : rt.secretKey));
}

export async function vtpassFetch(
  rt: VtpassRuntime,
  path: string,
  options: { method?: "GET" | "POST"; body?: Record<string, unknown>; timeoutMs?: number } = {},
): Promise<{ ok: boolean; status: number; data: any; timedOut: boolean }> {
  const method = options.method ?? "GET";
  const headers: Record<string, string> = {
    Accept: "application/json",
    "api-key": rt.apiKey,
  };
  if (method === "GET") {
    // VTPass docs: GET requests require api-key + public-key
    headers["public-key"] = rt.publicKey;
  } else {
    // VTPass docs: POST requests require api-key + secret-key
    headers["secret-key"] = rt.secretKey;
    headers["Content-Type"] = "application/json";
  }

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), options.timeoutMs ?? REQUEST_TIMEOUT_MS);
  try {
    const res = await fetch(`${rt.baseUrl}${path}`, {
      method,
      headers,
      body: method === "POST" ? JSON.stringify(options.body ?? {}) : undefined,
      signal: controller.signal,
    });
    const text = await res.text();
    let parsed: any = {};
    if (text) {
      try {
        parsed = JSON.parse(text);
      } catch {
        parsed = { raw_error: "Non-JSON response from VTPass" };
      }
    }
    return { ok: res.ok, status: res.status, data: parsed, timedOut: false };
  } catch (err: any) {
    const timedOut = err?.name === "AbortError";
    return {
      ok: false,
      status: timedOut ? 504 : 503,
      data: { code: timedOut ? "TIMEOUT" : "NETWORK_ERROR", response_description: timedOut ? "VTPass request timed out." : "Unable to reach VTPass." },
      timedOut,
    };
  } finally {
    clearTimeout(timer);
  }
}

/**
 * Ensures Request ID satisfies VTPass docs:
 * >= 12 chars, first 12 chars numeric YYYYMMDDHHII in Africa/Lagos (UTC+1).
 */
export function ensureVtpassRequestId(raw: unknown): string {
  const cleaned = String(raw ?? "").replace(/[^A-Za-z0-9_-]/g, "");
  if (/^\d{12}[A-Za-z0-9_-]*$/.test(cleaned)) {
    return cleaned.slice(0, 64);
  }
  const lagos = new Date(Date.now() + 3600 * 1000);
  const yyyy = lagos.getUTCFullYear();
  const mm = String(lagos.getUTCMonth() + 1).padStart(2, "0");
  const dd = String(lagos.getUTCDate()).padStart(2, "0");
  const hh = String(lagos.getUTCHours()).padStart(2, "0");
  const ii = String(lagos.getUTCMinutes()).padStart(2, "0");
  const suffix = cleaned || `${Date.now().toString().slice(-6)}${Math.floor(Math.random() * 1000).toString().padStart(3, "0")}`;
  return `${yyyy}${mm}${dd}${hh}${ii}${suffix}`.slice(0, 64);
}

/**
 * Normalizes Pay Lenses service IDs to official VTPass serviceIDs from offline docs.
 */
export function normalizeVtpassServiceId(raw: string): string {
  const s = raw.trim().toLowerCase();
  if (s === "port-harcourt" || s === "port-harcourt-electric" || s === "phed") return "portharcourt-electric";
  if (s === "9mobile") return "etisalat";
  if (s === "9mobile-data") return "etisalat-data";
  if (s === "smile") return "smile-direct";
  if (s === "kedco") return "kano-electric";
  if (s === "ikedc") return "ikeja-electric";
  if (s === "ekedc") return "eko-electric";
  if (s === "aedc") return "abuja-electric";
  if (s === "ibedc") return "ibadan-electric";
  if (s === "kaedco") return "kaduna-electric";
  if (s === "eedc") return "enugu-electric";
  if (s === "bedc") return "benin-electric";
  if (s === "jed") return "jos-electric";
  if (s === "yedc") return "yola-electric";
  if (s === "aba") return "aba-electric";
  return s;
}

const DEFINITE_FAIL_CODES = new Set([
  "010", "011", "012", "013", "014", "015", "016", "017", "018", "019",
  "021", "022", "023", "024", "025", "026", "027", "028", "030", "031",
  "032", "034", "035", "040", "085", "087", "091",
]);

export function parseVtpassOrderOutcome(
  httpOk: boolean,
  httpStatus: number,
  data: any,
  fallbackRef: string,
): { outcome: "delivered" | "pending" | "failed"; code: string; description: string; orderId: string; token: string | null; carddetails: string | null } {
  const code = String(data?.code ?? "").trim();
  const tx = data?.content?.transactions ?? {};
  const txStatus = String(tx?.status ?? "").toLowerCase();
  const desc = String(data?.response_description ?? "").trim();
  const orderId = String(tx?.transactionId ?? data?.requestId ?? fallbackRef);
  const purchasedCode = data?.purchased_code ? String(data.purchased_code) : null;
  const cardsRaw = data?.cards ?? data?.pins ?? tx?.cards ?? null;
  const carddetails = cardsRaw == null ? null : (typeof cardsRaw === "string" ? cardsRaw : JSON.stringify(cardsRaw));

  if (httpOk && code === "000" && txStatus === "delivered") {
    return {
      outcome: "delivered",
      code: "000",
      description: desc || "TRANSACTION SUCCESSFUL",
      orderId,
      token: purchasedCode || (data?.token ? String(data.token) : null),
      carddetails,
    };
  }

  // VTPass docs: 000 with initiated/pending, 099, 089, 083, timeouts, or unclear responses must stay pending
  if (
    code === "099" ||
    code === "089" ||
    code === "083" ||
    (code === "000" && (txStatus === "initiated" || txStatus === "pending" || txStatus === "")) ||
    httpStatus === 429 ||
    httpStatus >= 500 ||
    code === "TIMEOUT" ||
    code === "NETWORK_ERROR"
  ) {
    return {
      outcome: "pending",
      code: "099",
      description: desc || "TRANSACTION PENDING — Requerying VTPass status.",
      orderId,
      token: null,
      carddetails: null,
    };
  }

  if (DEFINITE_FAIL_CODES.has(code) || txStatus === "failed" || txStatus === "reversed" || !httpOk) {
    return {
      outcome: "failed",
      code: code || `HTTP_${httpStatus}`,
      description: desc || "Transaction failed on VTPass.",
      orderId: tx?.transactionId ? String(tx.transactionId) : "",
      token: null,
      carddetails: null,
    };
  }

  // Safe default per VTPass response-codes docs: treat unknown as pending and requery
  return {
    outcome: "pending",
    code: "099",
    description: desc || "Transaction outcome is pending verification.",
    orderId,
    token: null,
    carddetails: null,
  };
}
