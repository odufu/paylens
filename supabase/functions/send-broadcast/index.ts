import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const ONESIGNAL_APP_ID = Deno.env.get("ONESIGNAL_APP_ID") ?? "";
const ONESIGNAL_REST_API_KEY = Deno.env.get("ONESIGNAL_REST_API_KEY") ?? "";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

function jsonResp(payload: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(payload), { status, headers: corsHeaders });
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return jsonResp({ error: "Method not allowed" }, 405);
  }

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) {
      return jsonResp({ error: "Missing authorization token" }, 401);
    }

    const token = authHeader.substring(7);
    const adminClient = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

    const { data: { user }, error: userErr } = await adminClient.auth.getUser(token);
    if (userErr || !user) {
      return jsonResp({ error: "Invalid authorization token" }, 401);
    }

    const { data: profile } = await adminClient
      .from("profiles")
      .select("role")
      .eq("id", user.id)
      .maybeSingle();

    if ((profile?.role ?? "").toLowerCase() !== "admin") {
      return jsonResp({ error: "Unauthorized: Admin access required." }, 403);
    }

    const body = await req.json();
    const titleTemplate = String(body?.title_template ?? "").trim();
    const bodyTemplate = String(body?.body_template ?? "").trim();
    const category = String(body?.category ?? "promos").trim().toLowerCase();
    const audience = String(body?.audience ?? "all").trim().toLowerCase();
    const targetLanguage = String(body?.target_language ?? "all").trim().toLowerCase();
    const targetIds = Array.isArray(body?.target_profile_ids)
      ? body.target_profile_ids.filter((id: unknown) => typeof id === "string" && id.trim().length > 0)
      : null;
    const actionType = body?.action_type ? String(body.action_type).trim().toLowerCase() : null;
    const actionLabel = body?.action_label ? String(body.action_label).trim() : null;
    const actionPayload =
      body?.action_payload && typeof body.action_payload === "object" ? body.action_payload : {};

    if (!titleTemplate || !bodyTemplate) {
      return jsonResp({ error: "Title and message body are required." }, 400);
    }

    // Use caller's JWT context so auth.uid() inside RPC reflects the admin user
    const userClient = createClient(SUPABASE_URL, SUPABASE_ANON_KEY || SUPABASE_SERVICE_ROLE_KEY, {
      global: { headers: { Authorization: `Bearer ${token}` } },
    });

    const { data: rpcRes, error: rpcErr } = await userClient.rpc("admin_broadcast_notification", {
      p_title_template: titleTemplate,
      p_body_template: bodyTemplate,
      p_category: category,
      p_audience: audience,
      p_target_profile_ids: targetIds && targetIds.length > 0 ? targetIds : null,
      p_action_type: actionType === "none" ? null : actionType,
      p_action_label: actionLabel,
      p_action_payload: actionPayload,
      p_target_language: ["all", "en", "ha", "ig", "yo"].includes(targetLanguage) ? targetLanguage : "all",
    });

    if (rpcErr || !rpcRes) {
      console.error("admin_broadcast_notification failed:", rpcErr?.message);
      return jsonResp({ error: rpcErr?.message ?? "Broadcast failed." }, 500);
    }

    const campaignId = rpcRes.campaign_id as string;
    const recipientCount = Number(rpcRes.recipient_count ?? 0);
    const recipients = Array.isArray(rpcRes.recipients) ? rpcRes.recipients : [];

    // Optional closed-app OS push dispatch via OneSignal (easy turnkey provider for Android/iOS/Web)
    const pushConfigured = Boolean(ONESIGNAL_APP_ID && ONESIGNAL_REST_API_KEY);
    let pushSentCount = 0;

    if (pushConfigured && recipients.length > 0) {
      for (const r of recipients) {
        try {
          const osRes = await fetch("https://api.onesignal.com/notifications?c=push", {
            method: "POST",
            headers: {
              "Authorization": `Key ${ONESIGNAL_REST_API_KEY}`,
              "Content-Type": "application/json",
            },
            body: JSON.stringify({
              app_id: ONESIGNAL_APP_ID,
              include_aliases: { external_id: [r.profile_id] },
              target_channel: "push",
              headings: { en: r.title },
              contents: { en: r.body },
              data: {
                open_notifications: true,
                campaign_id: campaignId,
                category,
                action_type: actionType === "none" ? null : actionType,
                action_label: actionLabel,
                action_payload: r.action_payload ?? actionPayload,
              },
            }),
          });
          if (osRes.ok) {
            const osJson = await osRes.json();
            if (osJson?.id) pushSentCount++;
          }
        } catch (pushErr) {
          console.error(`OneSignal push error for ${r.profile_id}:`, pushErr);
        }
      }

      await adminClient
        .from("marketing_campaigns")
        .update({ push_configured: true, push_sent_count: pushSentCount })
        .eq("id", campaignId);
    }

    return jsonResp({
      success: true,
      campaign_id: campaignId,
      recipient_count: recipientCount,
      target_language: targetLanguage,
      push_configured: pushConfigured,
      push_sent_count: pushSentCount,
    });
  } catch (err: unknown) {
    const msg = err instanceof Error ? err.message : String(err);
    console.error("send-broadcast error:", msg);
    return jsonResp({ error: msg }, 500);
  }
});
