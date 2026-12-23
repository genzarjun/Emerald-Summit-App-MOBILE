// email-unsubscribe: turns off the Email updates switch
// (profiles.email_updates) for the account in an email's unsubscribe link.
// Nobody has to sign in; the link's signature is the proof
// (_shared/unsubscribe.ts).
//
//   POST { "u": "<account id>", "t": "<signature>" }
//       From the website's /unsubscribe page, when they press the button.
//   POST ?u=...&t=...
//       From Gmail's or Apple Mail's own Unsubscribe button (one-click,
//       RFC 8058).
//   GET ?u=...&t=...
//       Changes nothing, because mail scanners open links on their own. It
//       goes on to the website page.
//
// Secret: EMAIL_LINK_SECRET, the same one one-time-email signs with. Deploy
// with --no-verify-jwt.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { linkSecret, PAGE_URL, validLink } from "../_shared/unsubscribe.ts";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  const params = new URL(req.url).searchParams;
  if (req.method === "GET") {
    const query = new URLSearchParams({ u: params.get("u") ?? "", t: params.get("t") ?? "" });
    return new Response(null, { status: 302, headers: { Location: `${PAGE_URL}?${query}` } });
  }
  if (req.method !== "POST") return json({ ok: false, error: "use_post" }, 405);

  try {
    let u = params.get("u") ?? "";
    let t = params.get("t") ?? "";
    if (!u) {
      const body = await req.json().catch(() => null);
      u = String(body?.u ?? "");
      t = String(body?.t ?? "");
    }
    const secret = linkSecret();
    if (!secret) throw new Error("EMAIL_LINK_SECRET is not set");
    if (!(await validLink(u, t, secret))) return json({ ok: false, error: "bad_link" }, 400);

    const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
    // For a deleted account it changes nothing, and there is nobody to email.
    const { error } = await admin.rpc("turn_off_email_updates", { p_user_id: u });
    if (error) throw new Error(error.message);
    return json({ ok: true }, 200);
  } catch (e) {
    console.error("email-unsubscribe:", e instanceof Error ? e.message : String(e));
    return json({ ok: false, error: "failed" }, 500);
  }
});

function json(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json" },
  });
}
