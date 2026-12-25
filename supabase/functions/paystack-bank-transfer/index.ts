import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const PAYSTACK_SECRET = Deno.env.get("PAYSTACK_SECRET_KEY") ?? "";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

function jsonResp(payload: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function estimatePaystackFee(gross: number): number {
  const pct = Math.round(gross * 0.015 * 100) / 100;
  const flat = gross >= 2500 ? 100 : 0;
  const fee = Math.min(pct + flat, 2000);
  return Math.min(fee, Math.max(gross - 0.01, 0));
}

function generateReference(): string {
  const bytes = new Uint8Array(6);
  crypto.getRandomValues(bytes);
  const rand = Array.from(bytes)
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("")
    .toUpperCase();
  return `PL-BT-${Date.now()}-${rand}`;
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return jsonResp({ error: "Method not allowed" }, 405);
  }

  try {
    if (!PAYSTACK_SECRET) {
      return jsonResp({ error: "Payment service is temporarily unavailable.", fallback_checkout: true }, 500);
    }

    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) {
      return jsonResp({ error: "Missing authorization token" }, 401);
    }

    const token = authHeader.substring(7);
    const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
    const { data: { user }, error: userError } = await supabase.auth.getUser(token);
    if (userError || !user) {
      return jsonResp({ error: "Invalid authorization token" }, 401);
    }

    const reqBody = await req.json();
    const action = String(reqBody.action ?? "initiate").toLowerCase();

    // -----------------------------------------------------------------
    // ACTION 1: INITIATE TEMPORARY PAYSTACK BANK TRANSFER ACCOUNT
    // -----------------------------------------------------------------
    if (action === "initiate") {
      const numericAmount = Math.round(Number(reqBody.amount) * 100) / 100;
      if (!Number.isFinite(numericAmount) || numericAmount < 100 || numericAmount > 10000000) {
        return jsonResp({ error: "Amount must be between ₦100 and ₦10,000,000" }, 400);
      }

      const { data: profile } = await supabase
        .from("profiles")
        .select("full_name, email, phone")
        .eq("id", user.id)
        .maybeSingle();

      const rawPhone = (profile?.phone || user.phone || "").trim();
      const fallbackId = (rawPhone || user.id).replace(/\D/g, "") || user.id;
      const customerEmail = (profile?.email || user.email || "").trim() || `${fallbackId}@users.paylenze.com`;

      const reference = generateReference();
      const amountInKobo = Math.round(numericAmount * 100);
      const expiresAt = new Date(Date.now() + 30 * 60 * 1000); // 30 minutes (Paystack allows 15m - 8h)
      const expiresIso = expiresAt.toISOString();
      const estFee = estimatePaystackFee(numericAmount);
      const estNet = Math.round((numericAmount - estFee) * 100) / 100;

      const paystackRes = await fetch("https://api.paystack.co/charge", {
        method: "POST",
        headers: {
          "Authorization": `Bearer ${PAYSTACK_SECRET}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          email: customerEmail,
          amount: amountInKobo,
          reference,
          bank_transfer: {
            account_expires_at: expiresIso,
          },
          metadata: {
            user_id: user.id,
            phone: rawPhone,
            channel: "bank_transfer",
            customer_name: profile?.full_name ?? "Customer",
          },
        }),
      });

      const paystackJson = await paystackRes.json();
      const data = paystackJson?.data ?? {};

      const accountNumber = String(data.account_number ?? "").trim();
      const accountName = String(data.account_name ?? "PayLenze Checkout").trim();
      const bankName = String(data.bank?.name ?? data.bank_name ?? "Paystack Bank").trim();
      const returnedExpires = String(data.account_expires_at ?? expiresIso);
      const displayText = String(data.display_text ?? "Transfer the exact amount to the temporary account below.");

      if (!paystackRes.ok || !paystackJson?.status || !accountNumber) {
        const msg = String(paystackJson?.message ?? "Bank transfer channel is temporarily unavailable.");
        console.warn(`Paystack bank_transfer charge failed: ${msg}`);
        return jsonResp(
          {
            success: false,
            fallback_checkout: true,
            error: msg,
          },
          400,
        );
      }

      const { error: insertErr } = await supabase
        .from("wallet_funding_attempts")
        .insert({
          profile_id: user.id,
          reference: String(data.reference ?? reference),
          gross_amount: numericAmount,
          estimated_fee: estFee,
          estimated_net: estNet,
          account_number: accountNumber,
          account_name: accountName,
          bank_name: bankName,
          display_text: displayText,
          status: "pending",
          expires_at: returnedExpires,
        });

      if (insertErr) {
        console.error(`Failed saving funding attempt: ${insertErr.message}`);
      }

      return jsonResp({
        success: true,
        reference: String(data.reference ?? reference),
        account_number: accountNumber,
        account_name: accountName,
        bank_name: bankName,
        account_expires_at: returnedExpires,
        gross_amount: numericAmount,
        estimated_fee: estFee,
        estimated_net: estNet,
        display_text: displayText,
      });
    }

    // -----------------------------------------------------------------
    // ACTION 2: VERIFY TRANSFER STATUS (IDEMPOTENT WITH WEBHOOK)
    // -----------------------------------------------------------------
    if (action === "verify") {
      const reference = String(reqBody.reference ?? "").trim();
      if (!reference) {
        return jsonResp({ error: "Missing transfer reference" }, 400);
      }

      const { data: attempt, error: attemptErr } = await supabase
        .from("wallet_funding_attempts")
        .select("*")
        .eq("reference", reference)
        .eq("profile_id", user.id)
        .maybeSingle();

      if (attemptErr || !attempt) {
        return jsonResp({ error: "Funding session not found." }, 404);
      }

      // Already resolved
      if (attempt.status === "success" || attempt.status === "failed") {
        const { data: prof } = await supabase
          .from("profiles")
          .select("wallet_balance")
          .eq("id", user.id)
          .maybeSingle();

        return jsonResp({
          success: attempt.status === "success",
          status: attempt.status,
          reference,
          gross_amount: Number(attempt.gross_amount),
          gateway_fee: attempt.gateway_fee !== null ? Number(attempt.gateway_fee) : Number(attempt.estimated_fee),
          net_credited: attempt.net_credited !== null ? Number(attempt.net_credited) : Number(attempt.estimated_net),
          failure_reason: attempt.failure_reason,
          new_balance: prof?.wallet_balance ?? null,
        });
      }

      // Verify live with Paystack API
      const verifyRes = await fetch(
        `https://api.paystack.co/transaction/verify/${encodeURIComponent(reference)}`,
        {
          method: "GET",
          headers: { "Authorization": `Bearer ${PAYSTACK_SECRET}` },
        },
      );

      if (!verifyRes.ok) {
        // Check expiry locally if Paystack verify hiccups
        const isExpired = new Date(attempt.expires_at).getTime() <= Date.now();
        return jsonResp({
          success: false,
          status: isExpired ? "expired" : "pending",
          reference,
        });
      }

      const verifyJson = await verifyRes.json();
      const verified = verifyJson?.data ?? {};
      const txStatus = String(verified.status ?? "").toLowerCase();

      if (verifyJson?.status && txStatus === "success" && verified.currency === "NGN") {
        const metaUid = String(verified.metadata?.user_id ?? "");
        if (metaUid && metaUid !== user.id) {
          return jsonResp({ error: "Payment ownership mismatch" }, 403);
        }

        const amountInNaira = Number(verified.amount) / 100;
        const rawFees = verified.fees;
        const parsedFeeKobo = rawFees === null || rawFees === undefined ? Number.NaN : Number(rawFees);
        const gatewayFeeNaira =
          Number.isFinite(parsedFeeKobo) && parsedFeeKobo >= 0
            ? Math.round(parsedFeeKobo) / 100
            : null;

        const authInfo = verified.authorization ?? {};
        const senderName = (
          authInfo.sender_name ||
          verified.metadata?.sender_name ||
          [verified.customer?.first_name, verified.customer?.last_name].filter(Boolean).join(" ") ||
          ""
        ).trim() || null;
        const senderBank = (authInfo.sender_bank || authInfo.bank || "").trim() || null;

        const { data: creditData, error: creditError } = await supabase.rpc("credit_user_wallet", {
          target_user_id: user.id,
          amount_to_credit: amountInNaira,
          tx_reference: reference,
          p_sender_name: senderName,
          p_sender_bank: senderBank,
          p_provider: "Paystack",
          p_gateway_fee: gatewayFeeNaira,
        });

        if (creditError) {
          console.error(`Verify credit error: ${creditError.message}`);
          return jsonResp({ error: creditError.message }, 500);
        }

        const resolvedFee = Number(creditData?.gateway_fee ?? gatewayFeeNaira ?? attempt.estimated_fee);
        const resolvedNet = Number(creditData?.net_credited ?? (amountInNaira - resolvedFee));
        const resolvedBal = Number(creditData?.new_balance ?? creditData?.balance ?? 0);

        await supabase
          .from("wallet_funding_attempts")
          .update({
            status: "success",
            gateway_fee: resolvedFee,
            net_credited: resolvedNet,
            paid_at: new Date().toISOString(),
            updated_at: new Date().toISOString(),
          })
          .eq("reference", reference);

        return jsonResp({
          success: true,
          status: "success",
          reference,
          gross_amount: amountInNaira,
          gateway_fee: resolvedFee,
          net_credited: resolvedNet,
          new_balance: resolvedBal,
        });
      }

      if (txStatus === "failed" || txStatus === "reversed" || txStatus === "abandoned") {
        const reason = String(verified.gateway_response || "Bank transfer could not be completed.");
        await supabase
          .from("wallet_funding_attempts")
          .update({
            status: "failed",
            failure_reason: reason,
            updated_at: new Date().toISOString(),
          })
          .eq("reference", reference)
          .eq("status", "pending");

        return jsonResp({
          success: false,
          status: "failed",
          reference,
          failure_reason: reason,
        });
      }

      if (new Date(attempt.expires_at).getTime() <= Date.now()) {
        await supabase
          .from("wallet_funding_attempts")
          .update({
            status: "expired",
            failure_reason: "Temporary transfer account expired before payment was detected.",
            updated_at: new Date().toISOString(),
          })
          .eq("reference", reference)
          .eq("status", "pending");

        return jsonResp({
          success: false,
          status: "expired",
          reference,
          failure_reason: "Temporary transfer account expired before payment was detected.",
        });
      }

      return jsonResp({
        success: false,
        status: "pending",
        reference,
      });
    }

    return jsonResp({ error: "Invalid action. Use 'initiate' or 'verify'." }, 400);
  } catch (err: any) {
    console.error(`paystack-bank-transfer error: ${err.message}`);
    return jsonResp({ error: err.message, fallback_checkout: true }, 500);
  }
});
