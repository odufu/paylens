import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Content-Type": "application/json",
};

function json(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: CORS_HEADERS });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") {
    return json({ error: "Method not allowed" }, 405);
  }

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) {
      return json({ error: "Authentication required." }, 401);
    }
    const token = authHeader.slice(7).trim();
    const admin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

    const { data: { user }, error: authErr } = await admin.auth.getUser(token);
    if (authErr || !user) {
      return json({ error: "Invalid or expired session." }, 401);
    }

    const body = await req.json().catch(() => ({}));
    const password = typeof body?.password === "string" ? body.password : "";
    if (!password) {
      return json({ error: "Please enter your password to confirm deletion." }, 400);
    }

    // Load authoritative profile & financial state
    const { data: profile, error: profErr } = await admin
      .from("profiles")
      .select("id, role, phone, email, wallet_balance, cashback_balance")
      .eq("id", user.id)
      .maybeSingle();

    if (profErr || !profile) {
      return json({ error: "Account profile not found." }, 404);
    }

    if (String(profile.role).toLowerCase() === "admin") {
      return json(
        { error: "Admin accounts cannot be self-deleted. Reassign admin access first." },
        403,
      );
    }

    // Re-verify password via isolated token exchange before any destructive action
    const loginPayload: Record<string, string> = { password };
    const phone = String(profile.phone || user.phone || "").trim();
    const email = String(profile.email || user.email || "").trim();
    if (phone) {
      loginPayload.phone = phone;
    } else if (email) {
      loginPayload.email = email;
    } else {
      return json({ error: "Unable to verify credentials for this account." }, 400);
    }

    const verifyResp = await fetch(
      `${SUPABASE_URL}/auth/v1/token?grant_type=password`,
      {
        method: "POST",
        headers: {
          apikey: SUPABASE_ANON_KEY,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(loginPayload),
      },
    );
    if (!verifyResp.ok) {
      return json({ error: "Incorrect password. Account was not deleted." }, 401);
    }

    // Refuse deletion if user holds wallet/cashback balance or active locked budgets
    const walletBal = Number(profile.wallet_balance ?? 0);
    const cashbackBal = Number(profile.cashback_balance ?? 0);
    if (walletBal > 0 || cashbackBal > 0) {
      return json(
        {
          error:
            "Please clear your remaining wallet or cashback balance before deleting your account, or email hello@emeraldcodelines.codes for assistance.",
        },
        409,
      );
    }

    const { count: activeBudgets } = await admin
      .from("budgets")
      .select("id", { count: "exact", head: true })
      .eq("profile_id", user.id)
      .eq("status", "active")
      .gt("amount", 0);

    if ((activeBudgets ?? 0) > 0) {
      return json(
        {
          error:
            "You have active locked budgets. Please unlock or complete them before deleting your account.",
        },
        409,
      );
    }

    // Check if account has financial/audit ledger records requiring retention
    const [{ count: txCount }, { count: ledgerCount }, { count: bulkCount }] =
      await Promise.all([
        admin.from("transactions").select("id", { count: "exact", head: true }).eq("profile_id", user.id),
        admin.from("settlement_ledger").select("id", { count: "exact", head: true }).eq("user_id", user.id),
        admin.from("bulk_disbursements").select("id", { count: "exact", head: true }).eq("profile_id", user.id),
      ]);

    const hasFinancialHistory = (txCount ?? 0) > 0 || (ledgerCount ?? 0) > 0 || (bulkCount ?? 0) > 0;

    // Best-effort remove stored profile avatar files
    try {
      await admin.storage.from("profile").remove([
        `${user.id}.jpg`,
        `${user.id}.png`,
        `${user.id}.webp`,
      ]);
    } catch (_) {
      // ignore missing avatar
    }

    if (!hasFinancialHistory) {
      // No ledger history — safe to hard-delete auth user (cascades cleanly)
      const { error: delErr } = await admin.auth.admin.deleteUser(user.id);
      if (delErr) {
        return json({ error: "Could not complete account deletion. Please try again." }, 500);
      }
      return json({
        deleted: true,
        mode: "hard_delete",
        message: "Your PayLenze account and personal data have been permanently deleted.",
      });
    }

    // Financial history exists — purge PII & permanently disable login while keeping ledger integrity
    await Promise.all([
      admin.from("beneficiaries").delete().eq("profile_id", user.id),
      admin.from("bulk_receivers").delete().eq("profile_id", user.id),
      admin.from("bulk_receiver_lists").delete().eq("profile_id", user.id),
      admin.from("scheduled_bulk_subscriptions").delete().eq("profile_id", user.id),
      admin.from("notifications").delete().eq("profile_id", user.id),
      admin.from("device_fingerprints").delete().eq("profile_id", user.id),
      admin.from("kyc_verifications").delete().eq("profile_id", user.id),
      admin.from("sms_otp_codes").delete().eq("user_id", user.id),
    ]);

    const { error: anonErr } = await admin
      .from("profiles")
      .update({
        full_name: "Deleted User",
        phone: null,
        email: null,
        avatar_url: null,
        bvn_hash: null,
        kyc_verified: false,
        kyc_verified_name: null,
        kyc_tier: 0,
        paystack_account_number: "DELETED",
        paystack_bank_name: "DELETED",
        paystack_customer_code: "DELETED",
        transaction_pin: null,
        transaction_pin_hash: null,
        phone_verified: false,
        phone_verified_at: null,
        account_status: "frozen",
        freeze_reason: "Account deleted by user request",
      })
      .eq("id", user.id);

    if (anonErr) {
      return json({ error: "Failed to anonymize account profile." }, 500);
    }

    const randomPwd = crypto.randomUUID() + crypto.randomUUID();
    const { error: banErr } = await admin.auth.admin.updateUserById(user.id, {
      email: `deleted-${user.id}@deleted.paylenze.invalid`,
      email_confirm: false,
      password: randomPwd,
      ban_duration: "876000h",
      user_metadata: {},
      app_metadata: { deleted: true },
    });

    if (banErr) {
      return json({ error: "Failed to revoke account credentials." }, 500);
    }

    return json({
      deleted: true,
      mode: "anonymized",
      message:
        "Your PayLenze account has been deleted and your personal data erased. Anonymized financial records are retained strictly for accounting compliance.",
    });
  } catch (err) {
    return json(
      { error: err instanceof Error ? err.message : "Unexpected error deleting account." },
      500,
    );
  }
});
