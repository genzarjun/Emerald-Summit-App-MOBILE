// announcement-email: what the review page shows before a Summit announcement
// is posted. How many people it reaches, the email and push they'll get, and a
// test copy of the email. It never posts anything or emails anyone but the caller.
//
// The caller must be signed in and allowed to post to that audience
// (announcement_reach.sql checks). POST a JSON body:
//   { "mode": "preview" | "test", "title", "body", "discipline_id": null or id,
//     "attachments": [{ "name", "url"? }] }
//   preview -> { people, phones, emails, subject, html, push_title, push_body }
//   test    -> { sent_to }: one copy to the caller's own sign-in address
//
// The email is written by notification-email/render.ts, the same code as the
// real one, so deploy this function too when that file changes. The push reads
// as notify_from_announcement() (notifications_setup.sql) words it.
//
// Secrets: RESEND_API_KEY, BUG_REPORT_FROM and BUG_REPORT_TO, as broadcast.
// Deploy with --no-verify-jwt; it checks the session itself.

import { createClient, type SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";
import { logEmail } from "../_shared/log.ts";
import { pushBody } from "../_shared/text.ts";
import { renderEmail } from "../notification-email/render.ts";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
const MAX_TEXT = 100_000;

/** An error whose code the app and website look up. */
class Refused extends Error {
  constructor(message: string, readonly status = 400) {
    super(message);
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ ok: false, error: "use_post" }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
    const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
    const { data } = await admin.auth.getUser(token);
    const user = data?.user;
    if (!user?.email) throw new Refused("not_signed_in", 401);

    const body = await req.json().catch(() => ({}));
    if (body.mode !== "preview" && body.mode !== "test") throw new Refused("mode must be preview or test");
    const title = String(body.title ?? "").trim();
    const text = String(body.body ?? "").trim();
    if (!title || !text || title.length + text.length > MAX_TEXT) throw new Refused("bad_post");
    const disciplineId = body.discipline_id == null ? null : String(body.discipline_id);

    // Asked as the caller, so the database decides who may post there.
    const asCaller = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: `Bearer ${token}` } },
      auth: { persistSession: false },
    });
    const { data: reach, error: reachError } = await asCaller.rpc("announcement_reach", {
      p_discipline_id: disciplineId,
    });
    if (reachError) {
      if (reachError.message.includes("not_allowed")) throw new Refused("not_allowed", 403);
      throw new Error(reachError.message);
    }

    const { data: profile } = await admin.from("profiles").select("full_name, role").eq("id", user.id).maybeSingle();
    const { data: discipline } = disciplineId
      ? await admin.from("disciplines").select("name").eq("id", disciplineId).maybeSingle()
      : { data: null };
    const name = profile?.full_name?.trim() || null;
    // As announcement_author_from_profile() names the poster.
    const author = name ?? (profile?.role === "admin" ? "Summit Admin" : "Summit Volunteer");
    const where = disciplineId && (discipline?.name ?? disciplineId);
    const email = renderEmail([{
      kind: "post",
      title,
      body: text,
      author,
      discipline: where,
      attachments: files(body.attachments, url),
    }], name);

    if (body.mode === "preview") {
      return json({
        ok: true,
        ...reach,
        subject: email.subject,
        html: email.html,
        push_title: `${author} posted to ${where ?? "everyone"}`,
        push_body: pushBody(title),
      });
    }
    await refuseTestAccount(admin, user.email);
    const resendId = await send(user.email, email);
    await logEmail(admin, {
      type: "test",
      source: "announcement-email",
      email: user.email,
      title: email.subject,
      user_id: user.id,
      resend_id: resendId,
    });
    return json({ ok: true, sent_to: user.email });
  } catch (e) {
    if (e instanceof Refused) return json({ ok: false, error: e.message }, e.status);
    console.error("announcement-email:", e instanceof Error ? e.message : String(e));
    return json({ ok: false, error: "failed" }, 500);
  }
});

/** The app uploads files only on Post, so until then a file links to the post's page. */
function files(raw: unknown, url: string) {
  if (!Array.isArray(raw)) return [];
  return raw.slice(0, 50).map((f) => {
    const link = String(f?.url ?? "");
    return {
      name: String(f?.name ?? "").slice(0, 300),
      url: link.startsWith(`${url}/storage/v1/object/public/announcement_attachments/`)
        ? link
        : "https://emerald-summit.vercel.app/announcements",
    };
  });
}

/** Test accounts share a password, so they can't send email (as in broadcast). */
async function refuseTestAccount(admin: SupabaseClient, email: string) {
  const { data, error } = await admin.from("test_accounts").select("email")
    .ilike("email", email.replace(/[%_\\]/g, "\\$&")).limit(1);
  if (error) throw new Error(error.message);
  if (data?.length) throw new Refused("test_account", 403);
}

/** Returns Resend's id for it, if the answer can be read. */
async function send(to: string, email: { subject: string; html: string; text: string }): Promise<string | null> {
  const key = Deno.env.get("RESEND_API_KEY");
  const from = Deno.env.get("BUG_REPORT_FROM");
  if (!key || !from) throw new Refused("email_not_configured", 503);
  const replyTo = (Deno.env.get("BUG_REPORT_TO") ?? "").split(",")[0].trim();
  const res = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify({ from, to: [to], ...email, ...(replyTo ? { reply_to: replyTo } : {}) }),
    signal: AbortSignal.timeout(20_000),
  });
  if (!res.ok) throw new Error(`Resend ${res.status}: ${(await res.text()).slice(0, 300)}`);
  return (await res.json().catch(() => null))?.id ?? null;
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });
}
