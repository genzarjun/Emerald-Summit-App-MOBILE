// deleted-account-email: tells EAF each time someone deletes their account, so
// they can keep the person on their contact list or take them off. Who is
// waiting is in supabase/delete_my_account.sql; the words are in render.ts.
//
// Called only by the database, every 5 minutes while anything is waiting, with
// the `x-push-secret` header send-push uses. The body is {}.
//
// A row is removed once Resend accepts its email. Any other answer leaves it
// for the next run. Resend sends once for the same key, so an email that did go
// out isn't sent twice. Nothing about the person is printed or put in
// notification_log: they asked to be deleted.
//
// Secrets: PUSH_WEBHOOK_SECRET (as send-push), RESEND_API_KEY and
// BUG_REPORT_FROM (sender). Deploy with --no-verify-jwt; it checks the secret itself.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { type DeletedAccount, renderDeletedAccount } from "./render.ts";

const TO = "support@ehsacademics.org";
const BATCH = 50;

Deno.serve(async (req) => {
  const secret = Deno.env.get("PUSH_WEBHOOK_SECRET");
  if (!secret || !sameText(req.headers.get("x-push-secret") ?? "", secret)) {
    return json({ ok: false, error: "unauthorized" }, 401);
  }
  try {
    if (!Deno.env.get("RESEND_API_KEY") || !Deno.env.get("BUG_REPORT_FROM")) {
      throw new Error("RESEND_API_KEY or BUG_REPORT_FROM is not set");
    }
    const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
    const { data, error } = await admin
      .from("deleted_account_emails")
      .select("id, full_name, email, phone, role, future_programs, deleted_at")
      .order("deleted_at")
      .limit(BATCH);
    if (error) throw new Error(`reading failed: ${error.message}`);

    let sent = 0;
    let failed = 0;
    for (const account of (data ?? []) as DeletedAccount[]) {
      const problem = await send(account);
      if (problem) {
        failed++;
        console.error("deleted-account-email:", account.id, problem);
      } else {
        const { error: e } = await admin.from("deleted_account_emails").delete().eq("id", account.id);
        if (e) throw new Error(`removing a sent row failed: ${e.message}`);
        sent++;
      }
      await new Promise((r) => setTimeout(r, 150)); // under Resend's 10 a second
    }
    return json({ ok: failed === 0, sent, failed });
  } catch (e) {
    console.error("deleted-account-email:", message(e));
    return json({ ok: false, error: message(e) }, 500);
  }
});

/** Null once Resend has it, or what went wrong. */
async function send(account: DeletedAccount): Promise<string | null> {
  try {
    const res = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${Deno.env.get("RESEND_API_KEY")}`,
        "Content-Type": "application/json",
        "Idempotency-Key": `deleted-account-${account.id}`,
      },
      body: JSON.stringify({
        from: Deno.env.get("BUG_REPORT_FROM"),
        to: [TO],
        ...renderDeletedAccount(account),
      }),
      signal: AbortSignal.timeout(15_000),
    });
    if (res.ok) return null;
    // Only the error's name: the message can repeat what was sent.
    const name = (await res.json().catch(() => null))?.name;
    return `Resend ${res.status}${name ? `: ${name}` : ""}`;
  } catch (e) {
    return `network: ${message(e)}`;
  }
}

function sameText(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function message(e: unknown): string {
  return e instanceof Error ? e.message : String(e);
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}
