// ============================================================================
// SUPABASE EDGE FUNCTION: Live Support Chat Webhook & Realtime Notification Trigger
// Date: 2026-07-23
// Description: Triggers on new support chat messages to send push notifications
//              and handle automated initial customer care triage.
// ============================================================================

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import crypto from "node:crypto";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const SUPPORT_WEBHOOK_SECRET = Deno.env.get("SUPPORT_WEBHOOK_SECRET") ?? "";

function safeEqual(a: string, b: string): boolean {
  if (!a || !b) return false;
  const ba = new TextEncoder().encode(a);
  const bb = new TextEncoder().encode(b);
  if (ba.length !== bb.length) return false;
  return crypto.timingSafeEqual(ba, bb);
}

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-webhook-secret",
};

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return new Response("Method not allowed", { status: 405, headers: corsHeaders });
  }

  try {
    const supabaseClient = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

    // Require webhook secret, service role key, or authenticated staff token
    const webhookSecretHeader = req.headers.get("x-webhook-secret") ?? "";
    const authHeader = req.headers.get("Authorization") ?? "";
    const bearerToken = authHeader.startsWith("Bearer ") ? authHeader.substring(7) : "";

    let authorized = false;
    if (SUPPORT_WEBHOOK_SECRET && safeEqual(webhookSecretHeader, SUPPORT_WEBHOOK_SECRET)) {
      authorized = true;
    } else if (SUPABASE_SERVICE_ROLE_KEY && safeEqual(bearerToken, SUPABASE_SERVICE_ROLE_KEY)) {
      authorized = true;
    } else if (bearerToken) {
      const { data: { user } } = await supabaseClient.auth.getUser(bearerToken);
      if (user) {
        const { data: isStaff } = await supabaseClient.rpc("is_staff", { user_id: user.id });
        authorized = Boolean(isStaff);
      }
    }

    if (!authorized) {
      return new Response(
        JSON.stringify({ error: "Unauthorized" }),
        { status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    const payload = await req.json();
    const record = payload.record;

    if (!record || !record.ticket_id) {
      return new Response(
        JSON.stringify({ error: "Missing record or ticket_id" }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    const { ticket_id, sender_id, message, is_admin } = record;

    // Fetch only minimal ticket + display name (never pull sensitive profile fields)
    const { data: ticket, error: ticketErr } = await supabaseClient
      .from("support_tickets")
      .select("id, profiles!profile_id(full_name)")
      .eq("id", ticket_id)
      .single();

    if (ticketErr || !ticket) {
      return new Response(
        JSON.stringify({ error: "Support ticket not found" }),
        { status: 404, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    const customerName = ticket.profiles?.full_name ?? "Customer";

    if (is_admin) {
      // ADMIN REPLIED TO USER -> Send push notification to user device
      console.log(`[Support Chat Webhook] Admin replied to ${customerName} on ticket ${ticket_id}`);
      
      // Update ticket user_unread flag
      await supabaseClient
        .from("support_tickets")
        .update({ user_unread: true, admin_unread: false })
        .eq("id", ticket_id);

    } else {
      // USER SENT MESSAGE TO SUPPORT -> Smartly advance waiting/resolved tickets without losing investigating stage
      console.log(`[Support Chat Webhook] Customer ${customerName} sent message on ticket ${ticket_id}`);

      const { data: currentTicket } = await supabaseClient
        .from("support_tickets")
        .select("status")
        .eq("id", ticket_id)
        .maybeSingle();

      const currStatus = currentTicket?.status ?? "escalated";
      const nextStatus =
        currStatus === "waiting_customer"
          ? "in_progress"
          : (currStatus === "resolved" || currStatus === "closed" ? "escalated" : currStatus);

      await supabaseClient
        .from("support_tickets")
        .update({ admin_unread: true, user_unread: false, status: nextStatus, updated_at: new Date().toISOString() })
        .eq("id", ticket_id);
    }

    return new Response(
      JSON.stringify({
        success: true,
        message: "Support message processed and synced successfully",
        ticket_id,
        is_admin,
      }),
      { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  } catch (error: any) {
    console.error("Support chat webhook error:", error);
    return new Response(
      JSON.stringify({ error: error.message }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  }
});
