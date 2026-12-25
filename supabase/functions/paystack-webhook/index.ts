import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import crypto from "node:crypto";

const PAYSTACK_SECRET = Deno.env.get("PAYSTACK_SECRET_KEY") ?? "";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

function verifyPaystackSignature(bodyText: string, signature: string, secret: string): boolean {
  if (!secret || !signature) return false;
  const expectedHex = crypto
    .createHmac("sha512", secret)
    .update(bodyText)
    .digest("hex");

  const expectedBuf = new TextEncoder().encode(expectedHex);
  const receivedBuf = new TextEncoder().encode(signature.toLowerCase());
  if (expectedBuf.length !== receivedBuf.length) return false;
  return crypto.timingSafeEqual(expectedBuf, receivedBuf);
}

serve(async (req) => {
  if (req.method !== "POST") {
    return new Response("Method not allowed", { status: 405 });
  }

  try {
    if (!PAYSTACK_SECRET) {
      console.error("PAYSTACK_SECRET_KEY is not configured.");
      return new Response("Server misconfiguration", { status: 500 });
    }

    const signature = req.headers.get("x-paystack-signature") ?? "";
    const bodyText = await req.text();

    // 1. Strict constant-time HMAC-SHA512 webhook authenticity check
    if (!verifyPaystackSignature(bodyText, signature, PAYSTACK_SECRET)) {
      console.error("Invalid Paystack signature. Webhook call rejected.");
      return new Response("Unauthorized: invalid signature", { status: 401 });
    }

    const payload = JSON.parse(bodyText);
    const event = payload.event;
    console.log(`Processing verified Paystack webhook event: ${event}`);

    if (event === "charge.success") {
      const data = payload.data;
      const reference = data?.reference?.toString().trim();

      if (!reference) {
        return new Response("Missing transaction reference", { status: 400 });
      }

      // 2. Server-side verification with Paystack API (prevents stale/tampered payloads)
      const verifyRes = await fetch(
        `https://api.paystack.co/transaction/verify/${encodeURIComponent(reference)}`,
        {
          method: "GET",
          headers: {
            "Authorization": `Bearer ${PAYSTACK_SECRET}`,
          },
        }
      );

      if (!verifyRes.ok) {
        console.error(`Paystack verify API returned HTTP ${verifyRes.status} for ${reference}`);
        return new Response("Failed to verify transaction with Paystack", { status: 502 });
      }

      const verifyJson = await verifyRes.json();
      const verified = verifyJson?.data;
      if (!verifyJson?.status || verified?.status !== "success" || verified?.currency !== "NGN") {
        console.error(`Paystack verification rejected for ${reference}: status=${verified?.status}, currency=${verified?.currency}`);
        return new Response("Transaction verification failed", { status: 400 });
      }

      const amountInNaira = Number(verified.amount) / 100;
      if (!Number.isFinite(amountInNaira) || amountInNaira <= 0) {
        return new Response("Invalid transaction amount", { status: 400 });
      }

      // Extract exact Paystack processing fee in Naira (null triggers NG tariff fallback in RPC)
      const rawFees = verified.fees;
      const parsedFeeKobo = rawFees === null || rawFees === undefined ? Number.NaN : Number(rawFees);
      const gatewayFeeNaira =
        Number.isFinite(parsedFeeKobo) && parsedFeeKobo >= 0
          ? Math.round(parsedFeeKobo) / 100
          : null;

      const userId = String(verified.metadata?.user_id ?? "").trim();
      const uuidRegex = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
      if (!userId || !uuidRegex.test(userId)) {
        console.error("Missing or invalid user_id UUID in verified payment metadata.");
        return new Response("Missing or invalid user_id metadata", { status: 400 });
      }

      // 3. Extract sender telemetry for anti-mule name-match & third-party inflow scoring
      const authInfo = verified.authorization ?? {};
      const senderName = (
        authInfo.sender_name ||
        verified.metadata?.sender_name ||
        [verified.customer?.first_name, verified.customer?.last_name].filter(Boolean).join(" ") ||
        ""
      ).trim() || null;
      const senderBank = (authInfo.sender_bank || authInfo.bank || "").trim() || null;

      const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

      // 4. Atomic, idempotent net wallet credit (gross - Paystack fee) + anti-fraud deposit signal logging
      const { data: creditData, error: creditError } = await supabase.rpc("credit_user_wallet", {
        target_user_id: userId,
        amount_to_credit: amountInNaira,
        tx_reference: reference,
        p_sender_name: senderName,
        p_sender_bank: senderBank,
        p_provider: "Paystack",
        p_gateway_fee: gatewayFeeNaira,
      });

      if (creditError) {
        console.error(`Database crediting failed: ${creditError.message}`);
        return new Response(`Database Error: ${creditError.message}`, { status: 500 });
      }

      // Keep personalized funding modal attempt synced via Realtime
      await supabase
        .from("wallet_funding_attempts")
        .update({
          status: "success",
          gateway_fee: creditData?.gateway_fee ?? gatewayFeeNaira ?? null,
          net_credited: creditData?.net_credited ?? null,
          paid_at: new Date().toISOString(),
          updated_at: new Date().toISOString(),
        })
        .eq("reference", reference);

      console.log(
        `Deposit processed for ${userId}. Ref: ${reference} | Gross: ${amountInNaira} NGN | Fee: ${creditData?.gateway_fee ?? gatewayFeeNaira ?? "est"} NGN | Net: ${creditData?.net_credited ?? "ok"} NGN`
      );
      return new Response(
        JSON.stringify({ success: true, message: "Balance updated successfully", ...creditData }),
        { status: 200, headers: { "Content-Type": "application/json" } }
      );
    }

    if (event === "charge.failed") {
      const ref = payload?.data?.reference?.toString().trim();
      const reason = payload?.data?.gateway_response?.toString().trim() || "Payment failed at Paystack.";
      if (ref) {
        const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
        await supabase
          .from("wallet_funding_attempts")
          .update({
            status: "failed",
            failure_reason: reason,
            updated_at: new Date().toISOString(),
          })
          .eq("reference", ref)
          .eq("status", "pending");
      }
      return new Response(
        JSON.stringify({ success: true, message: "Failure recorded" }),
        { status: 200, headers: { "Content-Type": "application/json" } }
      );
    }

    return new Response(
      JSON.stringify({ success: true, message: "Unhandled event ignored" }),
      { status: 200, headers: { "Content-Type": "application/json" } }
    );
  } catch (err: any) {
    console.error(`Webhook runtime error: ${err.message}`);
    return new Response(`Server error: ${err.message}`, { status: 500 });
  }
});
