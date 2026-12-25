import { serve } from "https://deno.land/std@0.168.0/http/server.ts";

serve((req) => {
  const url = new URL(req.url);
  const reference = url.searchParams.get("reference") ?? url.searchParams.get("trxref") ?? "";
  const safeRef = reference.replace(/[^A-Za-z0-9_-]/g, "").slice(0, 64);

  const lines = [
    "Pay Lenses - Payment Submitted",
    "",
    "Your payment is being confirmed securely by Pay Lenses.",
    "Your wallet will update automatically once Paystack completes verification.",
  ];
  if (safeRef) {
    lines.push("", `Reference: ${safeRef}`);
  }
  lines.push("", "You can safely close this page and return to the Pay Lenses app.");

  return new Response(lines.join("\n"), {
    status: 200,
    headers: {
      "Content-Type": "text/plain; charset=utf-8",
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff",
    },
  });
});
