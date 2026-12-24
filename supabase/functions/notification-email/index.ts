// notification-email: the emails that go with the bell. News posts, personal
// notices, and each person's schedule the night before the Summit. What is
// waiting, who gets it and the on/off switch are in
// supabase/notification_emails.sql; the words are in render.ts.
//
// Called only by the database, every minute that something is due, with the
// `x-push-secret` header send-push uses. The body is {}, or for a look at one
// email, sent to one account and recorded nowhere:
//   { "test": { "user_id": "...", "items": [ ...Item in render.ts ] } }
//
// Each email is claimed first. If Resend never gives a clear answer it stays
// "sending" and isn't retried, since it may have gone out.
//
// Secrets: PUSH_WEBHOOK_SECRET (as send-push), and RESEND_API_KEY,
// BUG_REPORT_FROM (sender), BUG_REPORT_TO (Reply-To) and EMAIL_LINK_SECRET, as
// broadcast. Deploy with --no-verify-jwt; it checks the secret itself.

import { createClient, type SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";
import { linkSecret, unsubscribeLinks } from "../_shared/unsubscribe.ts";
import { type Item, needsUnsubscribe, renderEmail } from "./render.ts";

const BATCH = 100; // Resend's limit for one call
const MAX_MS = 90_000; // stop claiming well inside the function time limit

type Row = Item & { id: string; user_id: string; email: string; full_name: string | null };

/** One email: one row, or all of a person's notices. */
interface Outgoing {
  ids: string[];
  user_id: string;
  email: string;
  full_name: string | null;
  items: Item[];
}

Deno.serve(async (req) => {
  const secret = Deno.env.get("PUSH_WEBHOOK_SECRET");
  if (!secret || !sameText(req.headers.get("x-push-secret") ?? "", secret)) {
    return json({ ok: false, error: "unauthorized" }, 401);
  }
  try {
    // Checked before claiming, so nothing is taken that can't be sent.
    if (!Deno.env.get("RESEND_API_KEY") || !Deno.env.get("BUG_REPORT_FROM") || !linkSecret()) {
      throw new Error("RESEND_API_KEY, BUG_REPORT_FROM or EMAIL_LINK_SECRET is not set");
    }
    const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
    const body = await req.json().catch(() => ({}));
    if (body.test) return json(await sendTest(admin, body.test));

    const started = Date.now();
    let sent = 0;
    let failed = 0;
    let stopped: string | null = null;
    while (!stopped && Date.now() - started < MAX_MS) {
      const { data, error } = await admin.rpc("claim_notification_emails", { p_limit: BATCH });
      if (error) throw new Error(`claiming failed: ${error.message}`);
      const rows = (data ?? []) as Row[];
      if (!rows.length) break;
      const emails = group(rows);
      const result = await sendAndRecord(admin, emails);
      sent += result.sent;
      failed += result.failed;
      stopped = result.stopped;
    }
    if (stopped) console.error("notification-email stopped:", stopped);
    return json({ ok: stopped === null, sent, failed, stopped });
  } catch (e) {
    console.error("notification-email:", message(e));
    return json({ ok: false, error: message(e) }, 500);
  }
});

function group(rows: Row[]): Outgoing[] {
  const out: Outgoing[] = [];
  const notices = new Map<string, Outgoing>();
  for (const { id, user_id, email, full_name, ...item } of rows) {
    const mine = item.kind === "notice" ? notices.get(user_id) : undefined;
    if (mine) {
      mine.ids.push(id);
      mine.items.push(item);
      continue;
    }
    const next = { ids: [id], user_id, email, full_name, items: [item] };
    if (item.kind === "notice") notices.set(user_id, next);
    out.push(next);
  }
  return out;
}

async function sendAndRecord(admin: SupabaseClient, emails: Outgoing[]) {
  const total = { sent: 0, failed: 0, stopped: null as string | null };
  const record = async (which: Outgoing[], status: string, resendIds: (string | null)[] | null, error: string | null) => {
    const { error: e } = await admin.rpc("record_notification_emails", {
      p_ids: which.flatMap((m) => m.ids),
      p_status: status,
      p_resend_ids: resendIds && which.flatMap((m, i) => m.ids.map(() => resendIds[i] ?? null)),
      p_error: error,
    });
    if (e) throw new Error(`recording failed: ${e.message}`);
  };

  const result = await sendBatch(emails);
  if (result.ok) {
    await record(emails, "sent", result.ids, null);
    total.sent = emails.length;
    return total;
  }
  switch (result.kind) {
    case "bad_email":
      if (emails.length === 1) {
        await record(emails, "failed", null, result.error);
        total.failed = 1;
        return total;
      }
      // One bad address turns the whole batch down, so find it.
      for (const [i, one] of emails.entries()) {
        await sleep(150); // under Resend's 10 a second
        const r = await sendAndRecord(admin, [one]);
        total.sent += r.sent;
        total.failed += r.failed;
        if (r.stopped) {
          const rest = emails.slice(i + 1);
          if (rest.length) await record(rest, "pending", null, null);
          total.stopped = r.stopped;
          break;
        }
      }
      return total;
    case "refused": // the key, the quota or the domain: nobody got it
      await record(emails, "pending", null, result.error);
      break;
    case "unsure":
      await record(emails, "sending", null, result.error);
      break;
  }
  total.stopped = result.error;
  return total;
}

type BatchResult =
  | { ok: true; ids: (string | null)[] }
  | { ok: false; kind: "bad_email" | "refused" | "unsure"; error: string };

async function sendBatch(emails: Outgoing[]): Promise<BatchResult> {
  const secret = linkSecret()!;
  const replyTo = (Deno.env.get("BUG_REPORT_TO") ?? "").split(",")[0].trim();
  const payload = JSON.stringify(
    await Promise.all(emails.map(async (m) => {
      const links = needsUnsubscribe(m.items) ? await unsubscribeLinks(m.user_id, secret) : null;
      const { subject, html, text } = renderEmail(m.items, m.full_name, links?.page ?? null);
      return {
        from: Deno.env.get("BUG_REPORT_FROM"),
        to: [m.email],
        subject,
        html,
        text,
        ...(replyTo ? { reply_to: replyTo } : {}),
        ...(links
          ? {
            headers: {
              "List-Unsubscribe": `<${links.oneClick}>`,
              "List-Unsubscribe-Post": "List-Unsubscribe=One-Click",
            },
          }
          : {}),
      };
    })),
  );

  // Trying again is safe: with the same key and body Resend sends once.
  const key = `notification-${crypto.randomUUID()}`;
  let unsure = false;
  for (let attempt = 1; ; attempt++) {
    let error: string;
    try {
      const res = await fetch("https://api.resend.com/emails/batch", {
        method: "POST",
        headers: {
          Authorization: `Bearer ${Deno.env.get("RESEND_API_KEY")}`,
          "Content-Type": "application/json",
          "Idempotency-Key": key,
        },
        body: payload,
        signal: AbortSignal.timeout(20_000),
      });
      const answer = await res.text();
      if (res.ok) return { ok: true, ids: resendIds(answer) };
      error = `Resend ${res.status}: ${answer.slice(0, 300)}`;
      const retry = res.status >= 500 || res.status === 409 ||
        (res.status === 429 && answer.includes("rate_limit"));
      if (!retry) {
        const bad = res.status === 400 || res.status === 422;
        return { ok: false, kind: unsure ? "unsure" : bad ? "bad_email" : "refused", error };
      }
      if (res.status !== 429) unsure = true;
    } catch (e) {
      unsure = true;
      error = `network: ${message(e)}`;
    }
    if (attempt === 3) return { ok: false, kind: unsure ? "unsure" : "refused", error };
    await sleep(2000 * attempt);
  }
}

async function sendTest(admin: SupabaseClient, test: { user_id?: string; items?: Item[] }) {
  if (!test.items?.length) return { ok: false, error: "items is empty" };
  const { data, error } = await admin.auth.admin.getUserById(String(test.user_id));
  if (error || !data.user?.email) return { ok: false, error: "no such account" };
  const { data: profile } = await admin.from("profiles").select("full_name").eq("id", data.user.id).maybeSingle();
  const result = await sendBatch([{
    ids: [],
    user_id: data.user.id,
    email: data.user.email,
    full_name: profile?.full_name || null,
    items: test.items,
  }]);
  return result.ok ? { ok: true, test: true, resend_id: result.ids[0] ?? null } : { ok: false, error: result.error };
}

/** Accepted is accepted, even if the answer can't be read. */
function resendIds(text: string): (string | null)[] {
  try {
    return (JSON.parse(text)?.data ?? []).map((d: { id?: string }) => d?.id ?? null);
  } catch {
    return [];
  }
}

function sameText(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function sleep(ms: number) {
  return new Promise((r) => setTimeout(r, ms));
}

function message(e: unknown): string {
  return e instanceof Error ? e.message : String(e);
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}
