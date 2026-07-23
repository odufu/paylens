// ============================================================================
// SUPABASE EDGE FUNCTION: Live Support Chat Webhook & Realtime Notification Trigger
// Date: 2026-07-23
// Description: Triggers on new support chat messages to send push notifications
//              and handle automated initial customer care triage.
// ============================================================================

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const supabaseClient = createClient(
      Deno.env.get("SUPABASE_URL") ?? "",
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? ""
    );

    const payload = await req.json();
    const record = payload.record;

    if (!record || !record.ticket_id) {
      return new Response(
        JSON.stringify({ error: "Missing record or ticket_id" }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    const { ticket_id, sender_id, message, is_admin } = record;

    // Fetch ticket and customer profile details
    const { data: ticket, error: ticketErr } = await supabaseClient
      .from("support_tickets")
      .select("*, profiles!profile_id(*)")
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
      // USER SENT MESSAGE TO ADMIN -> Update ticket admin_unread flag
      console.log(`[Support Chat Webhook] Customer ${customerName} sent message on ticket ${ticket_id}`);

      await supabaseClient
        .from("support_tickets")
        .update({ admin_unread: true, user_unread: false, status: "escalated" })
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
