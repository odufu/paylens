import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const PAYSTACK_SECRET = Deno.env.get("PAYSTACK_SECRET_KEY") ?? "";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

serve(async (req) => {
  // CORS Headers
  if (req.method === "OPTIONS") {
    return new Response("ok", {
      headers: {
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Methods": "POST",
        "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
      },
    });
  }

  if (req.method !== "POST") {
    return new Response("Method not allowed", { status: 405 });
  }

  try {
    // 1. Get and verify user auth token
    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) {
      return new Response(JSON.stringify({ error: "Missing authorization token" }), {
        status: 401,
        headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
      });
    }

    const token = authHeader.substring(7);
    const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

    const { data: { user }, error: userError } = await supabase.auth.getUser(token);
    if (userError || !user) {
      return new Response(JSON.stringify({ error: "Invalid authorization token" }), {
        status: 401,
        headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
      });
    }

    // 2. Parse and strictly validate amount (₦100 – ₦10,000,000) & callback URL
    const { amount, callback_url } = await req.json();
    const numericAmount = Number(amount);
    if (!Number.isFinite(numericAmount) || numericAmount < 100 || numericAmount > 10000000) {
      return new Response(JSON.stringify({ error: "Amount must be between ₦100 and ₦10,000,000" }), {
        status: 400,
        headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
      });
    }

    let safeCallback = "io.supabase.mspay://payment-callback";
    if (typeof callback_url === "string") {
      const trimmedCb = callback_url.trim();
      if (trimmedCb.startsWith("io.supabase.mspay://") || trimmedCb.startsWith("https://")) {
        safeCallback = trimmedCb;
      }
    }

    // Paystack requires amount in Kobo (Naira * 100)
    const amountInKobo = Math.round(numericAmount * 100);

    // Resolve customer email (supports phone-only users without email)
    const { data: profile } = await supabase
      .from("profiles")
      .select("email, phone")
      .eq("id", user.id)
      .maybeSingle();

    const rawPhone = (profile?.phone || user.phone || "").trim();
    const fallbackId = (rawPhone || user.id).replace(/\D/g, "") || user.id;
    const customerEmail = (profile?.email || user.email || "").trim() || `${fallbackId}@users.paylenze.com`;

    // 3. Request transaction initialization from Paystack
    console.log(`Initializing payment of ${amount} NGN for ${customerEmail}`);
    const paystackResponse = await fetch("https://api.paystack.co/transaction/initialize", {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${PAYSTACK_SECRET}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        email: customerEmail,
        amount: amountInKobo,
        metadata: {
          user_id: user.id,
          phone: rawPhone,
        },
        callback_url: safeCallback,
      }),
    });

    const paystackResult = await paystackResponse.json();
    if (!paystackResponse.ok || !paystackResult.status) {
      return new Response(
        JSON.stringify({ error: `Paystack Initialization Failed: ${paystackResult.message}` }),
        {
          status: 400,
          headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
        }
      );
    }

    return new Response(
      JSON.stringify({
        success: true,
        authorization_url: paystackResult.data.authorization_url,
        reference: paystackResult.data.reference,
        access_code: paystackResult.data.access_code,
      }),
      {
        status: 200,
        headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
      }
    );
  } catch (err: any) {
    console.error(`Transaction initialization error: ${err.message}`);
    return new Response(JSON.stringify({ error: err.message }), {
      status: 500,
      headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
    });
  }
});
