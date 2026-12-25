// broadcast: a notification from an admin to everyone in the app (Profile ->
// Send a notification). Email from HTML the admin pastes, a push, or both.
// Pushes are refused until the BROADCAST_PUSH secret is "on".
//
// The caller must be signed in as an admin, and not on a test account (those
// share a password). POST a JSON body:
//   { "mode": "status" }
//       How many people an email, a push and its bell note reach, whether push
//       is on, past sends.
//   { "mode": "test", "subject", "html" }
//       One copy to the admin's own sign-in address. Only notification_log
//       records it.
//   { "mode": "send", "id", "subject"?, "html"?, "push_title"?, "push_body"? }
//       The real send. The same id again never sends twice.
//   { "mode": "finish", "id" }
//       Goes on with a send that stopped partway.
//
// Emails go out 100 to a Resend call. Each is claimed in broadcast_emails
// first. If Resend never gives a clear answer, those stay "sending" and are
// not retried, since they may have gone out.
//
// Tables and functions: supabase/broadcasts.sql. Secrets: RESEND_API_KEY,
// BUG_REPORT_FROM (sender), BUG_REPORT_TO (Reply-To) and EMAIL_LINK_SECRET,
// all shared with one-time-email. Deploy with --no-verify-jwt; it checks the
// session itself.

import { createClient, type SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";
import { linkSecret, unsubscribeLinks } from "../_shared/unsubscribe.ts";
import { fillName } from "../_shared/email.ts";
import { logEmail } from "../_shared/log.ts";
import { renderHtml } from "./render.ts";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
const BATCH = 100; // Resend's limit for one call
const MAX_MS = 90_000; // stop claiming well inside the function time limit
const MAX_HTML = 500_000;

interface Person {
  user_id: string;
  email: string;
  full_name: string | null;
}

/** An error whose message the app shows or looks up. */
class Refused extends Error {
  constructor(message: string, readonly status = 400) {
    super(message);
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ ok: false, error: "use_post" }, 405);
  try {
    const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
    const caller = await requireAdmin(admin, req);
    const body = await req.json().catch(() => ({}));

    switch (body.mode) {
      case "status": {
        const people = await rpc<number>(admin.rpc("broadcast_audience", {}, { count: "exact", head: true }), true);
        const push = await rpc<{ phones: number; bell: number }>(admin.rpc("broadcast_push_reach"));
        return json({
          ok: true,
          email_count: people,
          push_count: push.phones,
          bell_count: push.bell,
          push_enabled: pushEnabled(),
          history: await rpc(admin.rpc("broadcast_history")),
        });
      }
      case "test": {
        await refuseTestAccount(admin, caller.email);
        const { subject, html } = readEmail(body);
        const result = await sendBatch([caller], subject, html, null);
        if (!result.ok) throw new Refused(result.error, 502);
        await logEmail(admin, {
          type: "test",
          source: "broadcast",
          email: caller.email,
          title: fillName(subject, caller.full_name),
          user_id: caller.user_id,
          resend_id: result.ids[0],
        });
        return json({ ok: true, sent_to: caller.email });
      }
      case "send": {
        await refuseTestAccount(admin, caller.email);
        const id = readId(body);
        const email = body.html == null && body.subject == null ? null : readEmail(body);
        const push = body.push_title == null && body.push_body == null ? null : readPush(body);
        if (!email && !push) throw new Refused("nothing_to_send");
        if (push && !pushEnabled()) throw new Refused("push_off");
        if (email) requireEmailSetup();
        await rpc(admin.rpc("start_broadcast", {
          p_id: id,
          p_user_id: caller.user_id,
          p_sender_name: caller.full_name,
          p_subject: email?.subject ?? null,
          p_html: email?.html ?? null,
          p_push_title: push?.title ?? null,
          p_push_body: push?.body ?? null,
        }));
        return json(await run(admin, id));
      }
      case "finish":
        await refuseTestAccount(admin, caller.email);
        return json(await run(admin, readId(body)));
      default:
        throw new Refused("mode must be status, test, send or finish");
    }
  } catch (e) {
    if (e instanceof Refused) return json({ ok: false, error: e.message }, e.status);
    console.error("broadcast:", message(e));
    return json({ ok: false, error: "failed" }, 500);
  }
});

async function requireAdmin(admin: SupabaseClient, req: Request): Promise<Person> {
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const { data } = await admin.auth.getUser(token);
  const user = data?.user;
  if (!user?.email) throw new Refused("not_signed_in", 401);
  const { data: profile, error } = await admin.from("profiles")
    .select("full_name, role").eq("id", user.id).maybeSingle();
  if (error) throw new Error(error.message);
  if (profile?.role !== "admin") throw new Refused("admins_only", 403);
  return { user_id: user.id, email: user.email.toLowerCase(), full_name: profile.full_name || null };
}

async function refuseTestAccount(admin: SupabaseClient, email: string) {
  const { data, error } = await admin.from("test_accounts").select("email")
    .ilike("email", email.replace(/[%_\\]/g, "\\$&")).limit(1);
  if (error) throw new Error(error.message);
  if (data?.length) throw new Refused("test_account", 403);
}

/** Sends whatever is still waiting for one broadcast. */
async function run(admin: SupabaseClient, id: string) {
  const started = Date.now();
  const { data: broadcast, error } = await admin.from("broadcasts")
    .select("subject, html").eq("id", id).maybeSingle();
  if (error) throw new Error(error.message);
  if (!broadcast) throw new Refused("not_found", 404);

  let stopped: string | null = null;
  if (broadcast.html) {
    requireEmailSetup();
    while (!stopped && Date.now() - started < MAX_MS) {
      const people = await rpc<Person[]>(admin.rpc("claim_broadcast_emails", { p_id: id, p_limit: BATCH }));
      if (!people.length) break;
      stopped = await sendAndRecord(admin, id, people, broadcast.subject, broadcast.html);
    }
  }
  const [result] = await rpc<unknown[]>(admin.rpc("broadcast_history", { p_id: id }));
  return { ok: stopped === null, error: stopped, broadcast: result };
}

/** Returns why the run should stop, or null to go on. */
async function sendAndRecord(
  admin: SupabaseClient,
  id: string,
  people: Person[],
  subject: string,
  html: string,
): Promise<string | null> {
  const result = await sendBatch(people, subject, html, `broadcast-${crypto.randomUUID()}`);
  const record = (status: string, ids: (string | null)[] | null, error: string | null) =>
    rpc(admin.rpc("record_broadcast_emails", {
      p_id: id,
      p_emails: people.map((p) => p.email),
      p_status: status,
      p_resend_ids: ids,
      p_error: error,
    }));

  if (result.ok) {
    await record("sent", people.map((_, i) => result.ids[i] ?? null), null);
    return null;
  }
  switch (result.kind) {
    case "bad_email":
      // One bad address turns the whole batch down, so find it.
      if (people.length > 1) {
        for (const [i, p] of people.entries()) {
          await sleep(150); // under Resend's 10 a second
          const stop = await sendAndRecord(admin, id, [p], subject, html);
          if (stop) {
            const rest = people.slice(i + 1).map((r) => r.email);
            if (rest.length) {
              await rpc(admin.rpc("record_broadcast_emails", {
                p_id: id, p_emails: rest, p_status: "pending", p_resend_ids: null, p_error: null,
              }));
            }
            return stop;
          }
        }
        return null;
      }
      await record("failed", null, result.error);
      return null;
    case "refused": // the key, the quota or the domain: nobody got it
      await record("pending", null, result.error);
      return result.error;
    case "unsure":
      await record("sending", null, result.error);
      return result.error;
  }
}

type BatchResult =
  | { ok: true; ids: (string | null)[] }
  | { ok: false; kind: "bad_email" | "refused" | "unsure"; error: string };

async function sendBatch(people: Person[], subject: string, html: string, key: string | null): Promise<BatchResult> {
  requireEmailSetup();
  const secret = linkSecret()!;
  const replyTo = (Deno.env.get("BUG_REPORT_TO") ?? "").split(",")[0].trim();
  const payload = JSON.stringify(
    await Promise.all(people.map(async (p) => {
      const links = await unsubscribeLinks(p.user_id, secret);
      return {
        from: Deno.env.get("BUG_REPORT_FROM"),
        to: [p.email],
        subject: fillName(subject, p.full_name),
        html: renderHtml(html, p.full_name, links.page),
        ...(replyTo ? { reply_to: replyTo } : {}),
        headers: {
          "List-Unsubscribe": `<${links.oneClick}>`,
          "List-Unsubscribe-Post": "List-Unsubscribe=One-Click",
        },
      };
    })),
  );

  // Trying again is safe: with the same key and body Resend sends once.
  // Without a key (a test) there is only one try.
  let unsure = false;
  for (let attempt = 1; ; attempt++) {
    const last = key === null || attempt === 3;
    let error: string;
    try {
      const res = await fetch("https://api.resend.com/emails/batch", {
        method: "POST",
        headers: {
          Authorization: `Bearer ${Deno.env.get("RESEND_API_KEY")}`,
          "Content-Type": "application/json",
          ...(key ? { "Idempotency-Key": key } : {}),
        },
        body: payload,
        signal: AbortSignal.timeout(20_000),
      });
      const text = await res.text();
      if (res.ok) return { ok: true, ids: resendIds(text) };
      error = `Resend ${res.status}: ${text.slice(0, 300)}`;
      const retry = res.status >= 500 || res.status === 409 ||
        (res.status === 429 && text.includes("rate_limit"));
      if (!retry) {
        const bad = res.status === 400 || res.status === 422;
        return { ok: false, kind: unsure ? "unsure" : bad ? "bad_email" : "refused", error };
      }
      if (res.status !== 429) unsure = true;
    } catch (e) {
      unsure = true;
      error = `network: ${message(e)}`;
    }
    if (last) return { ok: false, kind: unsure ? "unsure" : "refused", error };
    await sleep(2000 * attempt);
  }
}

/** Accepted is accepted, even if the answer can't be read. */
function resendIds(text: string): (string | null)[] {
  try {
    return (JSON.parse(text)?.data ?? []).map((d: { id?: string }) => d?.id ?? null);
  } catch {
    return [];
  }
}

function requireEmailSetup() {
  if (!Deno.env.get("RESEND_API_KEY") || !Deno.env.get("BUG_REPORT_FROM") || !linkSecret()) {
    throw new Refused("email_not_configured");
  }
}

function pushEnabled(): boolean {
  return Deno.env.get("BROADCAST_PUSH") === "on";
}

function readId(body: Record<string, unknown>): string {
  const id = String(body.id ?? "");
  if (!/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id)) throw new Refused("bad_id");
  return id;
}

function readEmail(body: Record<string, unknown>) {
  const subject = String(body.subject ?? "").replace(/\s+/g, " ").trim();
  const html = String(body.html ?? "").trim();
  if (!subject || subject.length > 200) throw new Refused("bad_subject");
  if (!/<[a-z!]/i.test(html) || html.length > MAX_HTML) throw new Refused("bad_html");
  return { subject, html };
}

function readPush(body: Record<string, unknown>) {
  const title = String(body.push_title ?? "").trim();
  const text = String(body.push_body ?? "").trim();
  if (!title || !text || title.length > 100 || text.length > 1000) throw new Refused("bad_push");
  return { title, body: text };
}

// deno-lint-ignore no-explicit-any
async function rpc<T>(call: PromiseLike<any>, count = false): Promise<T> {
  const res = await call;
  if (res.error) throw new Error(`${res.error.message} (has broadcasts.sql been run?)`);
  return (count ? res.count : res.data) as T;
}

function sleep(ms: number) {
  return new Promise((r) => setTimeout(r, ms));
}

function message(e: unknown): string {
  return e instanceof Error ? e.message : String(e);
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json" },
  });
}
