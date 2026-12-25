import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const PAYSTACK_SECRET = Deno.env.get("PAYSTACK_SECRET_KEY") ?? "";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const BVN_HASH_SALT = Deno.env.get("BVN_HASH_SALT") ?? "";
const ALLOW_SIMULATED_DVA = Deno.env.get("ALLOW_SIMULATED_DVA") === "true";

async function sha256Hex(value: string): Promise<string> {
  const bytes = new TextEncoder().encode(value);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

serve(async (req) => {
  // Handle CORS preflight request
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
    // 1. Get auth token and verify user
    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) {
      return new Response(JSON.stringify({ error: "Missing authorization token" }), {
        status: 401,
        headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
      });
    }

    const token = authHeader.substring(7);
    const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

    // Fetch User from Supabase using authorization token
    const { data: { user }, error: userError } = await supabase.auth.getUser(token);
    if (userError || !user) {
      return new Response(JSON.stringify({ error: "Invalid authorization token" }), {
        status: 401,
        headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
      });
    }

    const userId = user.id;

    // Parse body for bvn and dob
    const { bvn, dob } = await req.json();
    if (!bvn || !/^\d{11}$/.test(String(bvn))) {
      return new Response(JSON.stringify({ error: "Valid 11-digit BVN is required" }), {
        status: 400,
        headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
      });
    }

    if (!BVN_HASH_SALT) {
      console.error("BVN_HASH_SALT secret is not configured.");
      return new Response(JSON.stringify({ error: "KYC service temporarily unavailable" }), {
        status: 500,
        headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
      });
    }

    // Prevent BVN reuse / synthetic mule-ring harvesting across multiple accounts
    const bvnHash = await sha256Hex(`${BVN_HASH_SALT}:${bvn}`);
    const { data: existingBvnOwner } = await supabase
      .from("profiles")
      .select("id")
      .eq("bvn_hash", bvnHash)
      .neq("id", userId)
      .maybeSingle();

    if (existingBvnOwner) {
      await supabase.from("risk_events").insert({
        profile_id: userId,
        rule_code: "DUPLICATE_BVN_ATTEMPT",
        severity: "critical",
        decision: "block",
        details: { matched_profile_id: existingBvnOwner.id },
      });
      return new Response(
        JSON.stringify({ error: "This BVN is already linked to another PayLenze account." }),
        {
          status: 409,
          headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
        }
      );
    }

    // 2. Fetch profile from database
    const { data: profile, error: profileError } = await supabase
      .from("profiles")
      .select("full_name, phone, email")
      .eq("id", userId)
      .single();

    if (profileError || !profile) {
      return new Response(JSON.stringify({ error: "User profile not found" }), {
        status: 400,
        headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
      });
    }

    // Split name into first and last name
    const nameParts = (profile.full_name ?? "User").trim().split(/\s+/);
    const firstName = nameParts[0] || "Customer";
    const lastName = nameParts.slice(1).join(" ") || "User";
    const customerPhone = (profile.phone || user.phone || "").trim();
    const fallbackId = (customerPhone || userId).replace(/\D/g, "") || userId;
    const customerEmail = (profile.email || user.email || "").trim() || `${fallbackId}@users.paylenze.com`;

    // 3. Create or Fetch customer on Paystack
    console.log(`Creating customer on Paystack: ${customerEmail}`);
    const customerResponse = await fetch("https://api.paystack.co/customer", {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${PAYSTACK_SECRET}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        email: customerEmail,
        first_name: firstName,
        last_name: lastName,
        phone: customerPhone,
      }),
    });

    const customerResult = await customerResponse.json();
    if (!customerResponse.ok || !customerResult.status) {
      return new Response(
        JSON.stringify({ error: `Paystack Customer Creation Failed: ${customerResult.message}` }),
        {
          status: 400,
          headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
        }
      );
    }

    const customerCode = customerResult.data.customer_code;
    console.log(`Paystack customer generated: ${customerCode}`);

    // 4. Submit Identification/BVN for verification
    console.log(`Submitting identification details for: ${customerCode}`);
    const idResponse = await fetch(`https://api.paystack.co/customer/${customerCode}/identification`, {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${PAYSTACK_SECRET}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        country: "NG",
        type: "bvn",
        value: bvn,
        first_name: firstName,
        last_name: lastName,
      }),
    });

    const idResult = await idResponse.json();
    const bvnIdentificationAccepted = idResponse.ok && Boolean(idResult.status);
    if (!bvnIdentificationAccepted) {
      console.warn(`Paystack Customer Identification verification issue: ${idResult.message}`);
      await supabase.from("kyc_verifications").insert({
        profile_id: userId,
        provider: "paystack",
        verification_type: "bvn",
        status: "failed",
        bvn_hash: bvnHash,
        raw_status: idResult.message ?? "verification_failed",
      });
    }

    // 5. Create Dedicated Virtual Account
    console.log(`Creating dedicated account for: ${customerCode}`);
    const accountResponse = await fetch("https://api.paystack.co/dedicated_account", {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${PAYSTACK_SECRET}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        customer: customerCode,
        preferred_bank: "wema-bank", // Can be wema-bank or titan-trust-bank
      }),
    });

    const accountResult = await accountResponse.json();
    let accountNumber = "";
    let bankName = "";
    let isSimulated = false;

    if (!accountResponse.ok || !accountResult.status) {
      const errorMsg = accountResult.message ?? "";
      if (
        ALLOW_SIMULATED_DVA &&
        (errorMsg.includes("not available for your business") ||
          errorMsg.includes("Starter Business") ||
          errorMsg.includes("Dedicated NUBAN"))
      ) {
        console.warn(`ALLOW_SIMULATED_DVA enabled; generating sandbox account for ${userId}`);
        isSimulated = true;
        let hash = 0;
        const combined = `${userId}_WEMA`;
        for (let i = 0; i < combined.length; i++) {
          hash = 31 * hash + combined.charCodeAt(i);
          hash = hash & 0xFFFFFFFF;
        }
        const suffix = Math.abs(hash).toString().padEnd(8, "6").substring(0, 8);
        accountNumber = `99${suffix}`;
        bankName = "Wema Bank (Simulated)";
      } else {
        return new Response(
          JSON.stringify({ error: `Paystack Dedicated Account Provisioning Failed: ${accountResult.message}` }),
          {
            status: 400,
            headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
          }
        );
      }
    } else {
      // Extract Wema Bank details
      const dedicatedAccount = accountResult.data.dedicated_accounts[0];
      if (!dedicatedAccount) {
        return new Response(
          JSON.stringify({ error: "No dedicated accounts returned from Paystack" }),
          {
            status: 500,
            headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
          }
        );
      }
      accountNumber = dedicatedAccount.account_number;
      bankName = dedicatedAccount.bank.name;
    }

    // 6. Save back to Supabase — never mark kyc_verified = true on failed/simulated BVN
    const verifiedFlag = bvnIdentificationAccepted && !isSimulated;
    console.log(`Saving account details to Supabase. Account: ${accountNumber}, Bank: ${bankName}, verified=${verifiedFlag}`);
    const { error: updateError } = await supabase
      .from("profiles")
      .update({
        paystack_account_number: accountNumber,
        paystack_bank_name: bankName,
        paystack_customer_code: customerCode,
        bvn_hash: bvnHash,
        kyc_verified: verifiedFlag,
        kyc_tier: verifiedFlag ? 2 : 1,
        kyc_verified_name: verifiedFlag ? profile.full_name : null,
        bvn_verified_at: verifiedFlag ? new Date().toISOString() : null,
      })
      .eq("id", userId);

    if (verifiedFlag) {
      await supabase.from("kyc_verifications").insert({
        profile_id: userId,
        provider: "paystack",
        verification_type: "bvn",
        status: "submitted",
        bvn_hash: bvnHash,
        verified_name: profile.full_name,
        raw_status: idResult.message ?? "submitted",
      });
    }

    if (updateError) {
      console.error(`Supabase update error: ${updateError.message}`);
      return new Response(
        JSON.stringify({ error: `Failed to save account details: ${updateError.message}` }),
        {
          status: 500,
          headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
        }
      );
    }

    return new Response(
      JSON.stringify({
        success: true,
        account_number: accountNumber,
        bank_name: bankName,
        customer_code: customerCode,
      }),
      {
        status: 200,
        headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
      }
    );
  } catch (err: any) {
    console.error(`Edge function runtime error: ${err.message}`);
    return new Response(JSON.stringify({ error: err.message }), {
      status: 500,
      headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
    });
  }
});
