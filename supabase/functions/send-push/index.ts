// send-push — sends new bell notes as push notifications through Firebase
// Cloud Messaging (FCM HTTP v1), which delivers to iPhones through APNs.
//
// Called only by the database (push_notifications.sql): after rows are added
// to `notifications`, the trigger POSTs them here with the `x-push-secret`
// header. Deploy with --no-verify-jwt; this checks the secret itself.
//
// Secrets:
//   PUSH_WEBHOOK_SECRET  — must match private.push_config.secret
//   FCM_SERVICE_ACCOUNT  — the Firebase service account JSON (Project settings
//                          → Service accounts → Generate new private key)
//
// A push Google turns away because it's busy is tried again, up to three times.
// A token FCM says is gone (app deleted, signed out offline) is removed from
// device_tokens. What happened to each push goes in notification_log.

import { createClient, type SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";
import { pushBody } from "../_shared/text.ts";

type Note = {
  id: string;
  user_id: string;
  kind: "announcement" | "notice" | "reminder";
  title: string;
  body: string;
  announcement_id: string | null;
  session_id: string | null;
};

type ServiceAccount = { project_id: string; client_email: string; private_key: string };

const CONCURRENCY = 20;

Deno.serve(async (req) => {
  const secret = Deno.env.get("PUSH_WEBHOOK_SECRET");
  if (!secret || !sameText(req.headers.get("x-push-secret") ?? "", secret)) {
    return json({ ok: false, error: "unauthorized" }, 401);
  }
  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );
  let notes: Note[] = [];
  try {
    const { notifications } = await req.json() as { notifications?: Note[] };
    if (!Array.isArray(notifications) || notifications.length === 0) {
      return json({ ok: true, sent: 0 });
    }
    notes = notifications;
    const tokens = await tokensFor(supabase, [...new Set(notifications.map((n) => n.user_id))]);

    const account = JSON.parse(Deno.env.get("FCM_SERVICE_ACCOUNT") ?? "{}") as ServiceAccount;
    if (!account.project_id || !account.client_email || !account.private_key) {
      throw new Error("FCM_SERVICE_ACCOUNT is missing or incomplete");
    }
    const accessToken = await getAccessToken(account);
    const url = `https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`;

    const jobs: { note: Note; token: string }[] = [];
    for (const note of notifications) {
      for (const token of tokens.get(note.user_id) ?? []) jobs.push({ note, token });
    }

    let sent = 0;
    const gone: string[] = [];
    const failures: string[] = [];
    const tallies = new Map(notifications.map((n): [string, Tally] => [n.id, { sent: 0, gone: 0, errors: [] }]));
    await eachLimited(jobs, CONCURRENCY, async ({ note, token }) => {
      const tally = tallies.get(note.id)!;
      try {
        const res = await fetchAgain(url, {
          method: "POST",
          headers: {
            Authorization: `Bearer ${accessToken}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({ message: message(note, token) }),
        });
        if (res.ok) {
          sent++;
          tally.sent++;
          return;
        }
        const text = await res.text();
        if (res.status === 404 || text.includes("UNREGISTERED")) {
          gone.push(token);
          tally.gone++;
          return;
        }
        tally.errors.push(`Google ${res.status}: ${text.slice(0, 300)}`);
      } catch (e) {
        tally.errors.push(`network: ${e instanceof Error ? e.message : String(e)}`);
      }
      if (failures.length < 5) failures.push(tally.errors.at(-1)!);
    });
    await record(supabase, [...tallies].map(([id, t]) => ({ id, ...outcome(t) })));

    if (gone.length > 0) {
      const { error } = await supabase.from("device_tokens").delete().in("token", gone);
      if (error) console.error("Removing old tokens failed:", error.message);
    }
    if (failures.length > 0) console.error("Some pushes failed:", failures);
    return json({ ok: true, sent, removed: gone.length, failed: jobs.length - sent - gone.length });
  } catch (e) {
    console.error(e);
    const error = e instanceof Error ? e.message : String(e);
    // Only what comes before the first push can throw, so none went out.
    await record(supabase, notes.map((n) => ({ id: n.id, status: "failed", detail: error.slice(0, 500) })));
    return json({ ok: false, error }, 500);
  }
});

/** One note's pushes, over all of that person's phones. */
type Tally = { sent: number; gone: number; errors: string[] };

function outcome({ sent, gone, errors }: Tally): { status: string; detail: string } {
  const phones = sent + gone + errors.length;
  if (phones === 0) return { status: "skipped", detail: "No phone signed in to the app" };
  const parts = [sent === phones ? `${phones} phone${phones === 1 ? "" : "s"}` : `${sent} of ${phones} phones`];
  if (gone) parts.push(`${gone} no longer had the app`);
  if (errors.length) parts.push(errors[0]);
  return { status: sent > 0 ? "sent" : "failed", detail: parts.join("; ") };
}

/** Writes what happened to notification_log. A problem here is only printed. */
async function record(supabase: SupabaseClient, results: { id: string; status: string; detail: string }[]) {
  if (results.length === 0) return;
  try {
    const { error } = await supabase.rpc("record_pushes", { p_results: results });
    if (error) console.error("notification_log:", error.message);
  } catch (e) {
    console.error("notification_log:", e);
  }
}

/// The push for one note on one phone. The tap target rides in `data`.
function message(note: Note, token: string) {
  const data: Record<string, string> = { kind: note.kind, notification_id: note.id };
  if (note.announcement_id) data.announcement_id = note.announcement_id;
  if (note.session_id) data.session_id = note.session_id;
  return {
    token,
    notification: { title: note.title, body: pushBody(note.body) },
    data,
    apns: { payload: { aps: { sound: "default" } } },
    android: { priority: "HIGH", notification: { sound: "default" } },
  };
}

/// Busy answers mean nothing was sent, so trying again can't send twice.
async function fetchAgain(url: string, init: RequestInit): Promise<Response> {
  for (let attempt = 1; ; attempt++) {
    const res = await fetch(url, init);
    if (attempt === 3 || ![429, 500, 502, 503].includes(res.status)) return res;
    await res.body?.cancel();
    await new Promise((r) => setTimeout(r, 1000 * attempt));
  }
}

async function tokensFor(supabase: SupabaseClient, userIds: string[]) {
  const byUser = new Map<string, string[]>();
  // In chunks, so a post to everyone doesn't make one huge URL.
  for (let i = 0; i < userIds.length; i += 100) {
    const { data, error } = await supabase
      .from("device_tokens").select("token, user_id")
      .in("user_id", userIds.slice(i, i + 100));
    if (error) throw new Error(`Reading device tokens failed: ${error.message}`);
    for (const row of data ?? []) {
      const list = byUser.get(row.user_id) ?? [];
      list.push(row.token);
      byUser.set(row.user_id, list);
    }
  }
  return byUser;
}

async function eachLimited<T>(items: T[], limit: number, run: (item: T) => Promise<void>) {
  let next = 0;
  const worker = async () => {
    while (next < items.length) {
      const item = items[next++];
      try {
        await run(item);
      } catch (e) {
        console.error("Push request failed:", e);
      }
    }
  };
  await Promise.all(Array.from({ length: Math.min(limit, items.length) }, worker));
}

// ---- Google service-account sign-in (same as sync-allowlist) ----------------

function base64url(bytes: Uint8Array): string {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function pemToPkcs8(pem: string): ArrayBuffer {
  const b64 = pem
    .replace(/-----BEGIN PRIVATE KEY-----/, "")
    .replace(/-----END PRIVATE KEY-----/, "")
    .replace(/\s+/g, "");
  const bin = atob(b64);
  const buf = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) buf[i] = bin.charCodeAt(i);
  return buf.buffer;
}

async function getAccessToken(account: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const enc = new TextEncoder();
  const header = base64url(enc.encode(JSON.stringify({ alg: "RS256", typ: "JWT" })));
  const claim = base64url(enc.encode(JSON.stringify({
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  })));
  const signingInput = `${header}.${claim}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToPkcs8(account.private_key.replace(/\\n/g, "\n")),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = new Uint8Array(
    await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, enc.encode(signingInput)),
  );
  const res = await fetchAgain("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${signingInput}.${base64url(sig)}`,
    }),
  });
  if (!res.ok) throw new Error(`Google token exchange failed: ${await res.text()}`);
  return (await res.json()).access_token as string;
}

function sameText(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
