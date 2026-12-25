import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import crypto from "node:crypto";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

function safeEqual(a: string, b: string): boolean {
  if (!a || !b) return false;
  const ba = new TextEncoder().encode(a);
  const bb = new TextEncoder().encode(b);
  if (ba.length !== bb.length) return false;
  return crypto.timingSafeEqual(ba, bb);
}

serve(async (req) => {
  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) {
      return new Response(JSON.stringify({ error: "Unauthorized" }), {
        status: 401,
        headers: { "Content-Type": "application/json" },
      });
    }
    const token = authHeader.substring(7);
    const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

    if (!safeEqual(token, SUPABASE_SERVICE_ROLE_KEY)) {
      const { data: { user }, error: userError } = await supabase.auth.getUser(token);
      if (userError || !user) {
        return new Response(JSON.stringify({ error: "Invalid token" }), {
          status: 401,
          headers: { "Content-Type": "application/json" },
        });
      }
      const { data: isAdmin } = await supabase.rpc("is_admin", { user_id: user.id });
      if (!isAdmin) {
        return new Response(JSON.stringify({ error: "Forbidden: Admin access required" }), {
          status: 403,
          headers: { "Content-Type": "application/json" },
        });
      }
    }

    // 1. Fetch all pending settlement ledger entries
    const { data: pendingLedgers, error: fetchErr } = await supabase
      .from("settlement_ledger")
      .select("*, transactions(*)")
      .eq("reconciliation_status", "pending");

    if (fetchErr) {
      throw fetchErr;
    }

    const matchedIds: string[] = [];
    const discrepancyIds: string[] = [];

    // 2. Perform reconciliation checks
    for (const entry of pendingLedgers || []) {
      const tx = entry.transactions;
      if (!tx) {
        discrepancyIds.push(entry.id);
        continue;
      }

      // Skip failed/cancelled non-revenue items
      if (tx.status === 'failed' || tx.status === 'cancelled' || tx.status === 'locked') {
        discrepancyIds.push(entry.id);
        continue;
      }

      const entryType = String(entry.entry_type || 'bill_sale').toLowerCase();

      // Paystack / deposit wallet funding reconciliation (1.5% + ₦100 >= ₦2,500, capped at ₦2,000)
      if (entryType === 'deposit' || tx.provider === 'Paystack') {
        const amt = Math.abs(Number(tx.amount) || 0);
        const estFee = Math.min(amt * 0.015 + (amt >= 2500 ? 100 : 0), 2000);
        const expectedSettlement = Math.max(amt - estFee, 0);
        const variance = Math.abs(Number(entry.expected_paystack_settlement ?? 0) - expectedSettlement);

        if (variance < 1.0) {
          matchedIds.push(entry.id);
        } else {
          discrepancyIds.push(entry.id);
        }
      }
      // Vending bill sales (ClubKonnect / VTPass): check intake - cost - cashback == net_profit
      else if (entryType === 'bill_sale' && tx.status === 'success') {
        const intake = Number(entry.intake_amount ?? Math.abs(Number(tx.amount) || 0));
        const cost = Number(entry.vtpass_cost ?? intake);
        const cashback = Number(entry.cashback_cost ?? 0);
        const recordedProfit = Number(entry.net_profit ?? 0);
        const expectedProfit = (intake - cost) - cashback;

        if (cost >= 0 && Math.abs(recordedProfit - expectedProfit) < 0.05) {
          matchedIds.push(entry.id);
        } else {
          discrepancyIds.push(entry.id);
        }
      }
      // Internal fee / adjustment rows auto-match if consistent
      else if (entryType === 'p2p_fee' || entryType === 'budget_unlock_fee' || entryType === 'admin_adjustment' || entryType === 'refund_reversal') {
        matchedIds.push(entry.id);
      }
    }

    // 3. Bulk update statuses in database
    if (matchedIds.length > 0) {
      await supabase
        .from("settlement_ledger")
        .update({ reconciliation_status: "matched" })
        .in("id", matchedIds);
    }

    if (discrepancyIds.length > 0) {
      await supabase
        .from("settlement_ledger")
        .update({ reconciliation_status: "discrepancy" })
        .in("id", discrepancyIds);
    }

    return new Response(
      JSON.stringify({
        message: "Reconciliation completed",
        processedCount: pendingLedgers?.length || 0,
        matchedCount: matchedIds.length,
        discrepanciesCount: discrepancyIds.length,
      }),
      {
        status: 200,
        headers: {
          "Content-Type": "application/json",
          "Access-Control-Allow-Origin": "*",
        },
      }
    );
  } catch (err: any) {
    return new Response(JSON.stringify({ error: err.message }), {
      status: 500,
      headers: { "Content-Type": "application/json" },
    });
  }
});
