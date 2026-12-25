// one-time-email: an email that goes to each person in a group once. Run by
// hand with curl; nothing calls it on its own. Steps and the email texts for
// review are in ONE_TIME_EMAILS.md at the repo root.
//
// Campaigns (their texts are in the file named):
//   pick-tracks  an account but no tracks yet (pick_tracks.ts)
//   app-launch   the app is out (app_launch.ts); needs APP_STORE_URL and
//                PLAY_STORE_URL, so it can't go out before both are set
//
// POST with header x-email-secret: <ONE_TIME_EMAIL_SECRET> and a JSON body:
//   { "campaign": "pick-tracks" }
//       Dry run: sends nothing, writes nothing. How many people are left, by
//       role. Add "list": true for their names and addresses. Needs
//       one_time_emails.sql.
//   { "campaign": "pick-tracks", "mode": "test", "to": "you@example.com" }
//       Sends one copy to that address only. Only notification_log records it,
//       so it can be repeated. Uses that account's name and role. "name", "role" and
//       "onboarded" in the body replace them, to see the other versions.
//   { "campaign": "pick-tracks", "mode": "send", "confirm": "send pick-tracks to everyone" }
//       The real send, one person at a time, up to MAX_PER_RUN a call. Needs
//       one_time_emails.sql. Call again until "remaining" is 0.
//   { ..., "mode": "send", "only": ["a@x.org", ...], "confirm": "send pick-tracks to 2 people" }
//       The same, but only to addresses on that list (the number is how many
//       are on it). Anyone on it who no longer fits the campaign is skipped.
//
// Each person is claimed in one_time_emails before their email is sent, so a
// re-run, or two runs at once, can't email anyone twice. If Resend refuses
// one (4xx) it is marked "failed" and the next run tries it again. If Resend
// can't be reached or answers 5xx, the email may have gone out, so that row
// stays "sending", is never retried on its own, and the run stops.
//
// Secrets: ONE_TIME_EMAIL_SECRET (any long random string). RESEND_API_KEY,
// BUG_REPORT_FROM (the sender) and BUG_REPORT_TO (Reply-To) are the ones
// bug-report-email uses. EMAIL_LINK_SECRET signs the unsubscribe links; every
// email has one, and the real send refuses to start without it. Deploy with --no-verify-jwt; it checks the secret.

import { createClient, type SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";
import { linkSecret, type UnsubscribeLinks, unsubscribeLinks } from "../_shared/unsubscribe.ts";
import { logEmail } from "../_shared/log.ts";
import { appLaunchEmail } from "./app_launch.ts";
import { pickTracksEmail } from "./pick_tracks.ts";
import type { Email, Person } from "./shared.ts";

const MAX_PER_RUN = 80; // about a minute, inside the function time limit
const PAUSE_MS = 600; // under Resend's per-second limit

type Recipient = Omit<Person, "unsubscribe"> & { user_id: string };

interface Campaign {
  render: (p: Person) => Email;
  /** Why the real send can't start yet, or null. */
  blocked: () => string | null;
}

const CAMPAIGNS: Record<string, Campaign> = {
  "pick-tracks": { render: pickTracksEmail, blocked: () => null },
  "app-launch": {
    render: (p) => {
      const { appStore, googlePlay } = storeLinks();
      return appLaunchEmail(p, {
        appStore: appStore ?? "[APP STORE LINK NOT SET]",
        googlePlay: googlePlay ?? "[GOOGLE PLAY LINK NOT SET]",
      });
    },
    blocked: () => {
      const { appStore, googlePlay } = storeLinks();
      return appStore && googlePlay ? null : "APP_STORE_URL and PLAY_STORE_URL must both be set to real store links";
    },
  },
};

Deno.serve(async (req) => {
  const secret = Deno.env.get("ONE_TIME_EMAIL_SECRET");
  if (!secret || !sameText(req.headers.get("x-email-secret") ?? "", secret)) {
    return json({ ok: false, error: "unauthorized" }, 401);
  }
  if (req.method !== "POST") return json({ ok: false, error: "use_post" }, 405);

  try {
    const body = await req.json().catch(() => ({}));
    const id = String(body.campaign ?? "");
    const campaign = Object.hasOwn(CAMPAIGNS, id) ? CAMPAIGNS[id] : null;
    if (!campaign) {
      return json({ ok: false, error: `campaign must be one of: ${Object.keys(CAMPAIGNS).join(", ")}` }, 400);
    }
    const mode = String(body.mode ?? "dry_run");
    const admin = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    if (mode === "dry_run") {
      const { people, ...counts } = await audience(admin, id);
      return json({
        ok: true,
        mode,
        campaign: id,
        blocked: campaign.blocked(),
        ...counts,
        ...(body.list === true
          ? { people: people.map((p) => ({ name: p.full_name, email: p.email, role: p.role, finished_sign_up: p.onboarded })) }
          : {}),
      });
    }

    if (!Deno.env.get("RESEND_API_KEY") || !Deno.env.get("BUG_REPORT_FROM")) {
      return json({ ok: false, error: "email_not_configured" }, 400);
    }

    if (mode === "test") {
      const to = String(body.to ?? "").trim().toLowerCase();
      // One address: no spaces, commas or angle brackets.
      if (!/^[^\s@,;<>]+@[^\s@,;<>]+\.[^\s@,;<>]+$/.test(to)) return json({ ok: false, error: "bad_to" }, 400);
      const { data: profile, error } = await admin.from("profiles")
        .select("id, full_name, role, onboarded")
        .ilike("email", to.replace(/[%_\\]/g, "\\$&")).limit(1).maybeSingle();
      if (error) throw new Error(`reading the profile failed: ${error.message}`);
      const secret = linkSecret();
      const links = profile && secret ? await unsubscribeLinks(profile.id, secret) : null;
      const person: Person = {
        unsubscribe: links?.page ?? null,
        email: to,
        full_name: typeof body.name === "string" ? body.name : profile?.full_name || null,
        role: typeof body.role === "string" ? body.role : profile?.role ?? "participant",
        onboarded: typeof body.onboarded === "boolean" ? body.onboarded : profile?.onboarded ?? true,
      };
      const email = campaign.render(person);
      const result = await send(to, email, links, null);
      if (!result.ok) return json({ ok: false, error: result.error }, 502);
      await logEmail(admin, {
        type: "test",
        source: "one-time-email",
        email: to,
        title: email.subject,
        user_id: profile?.id,
        resend_id: result.id,
      });
      return json({ ok: true, mode, campaign: id, sent_to: to, subject: email.subject, name: person.full_name, role: person.role, finished_sign_up: person.onboarded, unsubscribe_link: links !== null, resend_id: result.id });
    }

    if (mode === "send") {
      let only: string[] | null = null;
      if (body.only !== undefined) {
        if (!Array.isArray(body.only) || !body.only.length || !body.only.every((e: unknown) => typeof e === "string" && e.includes("@"))) {
          return json({ ok: false, error: "only must be a list of addresses" }, 400);
        }
        only = [...new Set((body.only as string[]).map((e) => e.trim().toLowerCase()))];
      }
      const confirm = `send ${id} to ${only ? `${only.length} people` : "everyone"}`;
      if (body.confirm !== confirm) return json({ ok: false, error: `confirm must be "${confirm}"` }, 400);
      const blocked = campaign.blocked();
      if (blocked) return json({ ok: false, error: blocked }, 400);
      return json(await sendRun(admin, id, campaign, only));
    }

    return json({ ok: false, error: "mode must be dry_run, test or send" }, 400);
  } catch (e) {
    console.error("one-time-email:", message(e));
    return json({ ok: false, error: message(e) }, 500);
  }
});

async function sendRun(admin: SupabaseClient, id: string, campaign: Campaign, only: string[] | null) {
  const secret = linkSecret();
  if (!secret) return { ok: false, error: "EMAIL_LINK_SECRET is not set, so emails would have no unsubscribe link" };
  const started = new Date().toISOString();
  let sent = 0;
  let failed = 0;
  let stopped: string | null = null;

  while (sent + failed < MAX_PER_RUN) {
    const { data, error } = await admin.rpc("claim_one_time_email", {
      p_campaign: id,
      p_run_started: started,
      p_only: only,
    });
    if (error) {
      stopped = `couldn't claim the next person: ${error.message}`;
      break;
    }
    const person = ((data ?? []) as Recipient[])[0];
    if (!person) break;

    const links = await unsubscribeLinks(person.user_id, secret);
    const email = campaign.render({ ...person, unsubscribe: links.page });
    const result = await send(person.email, email, links, `${id}-${person.user_id}`);
    const record = result.ok
      ? { status: "sent", resend_id: result.id, sent_at: new Date().toISOString() }
      : { status: result.refused ? "failed" : "sending", error: result.error };
    const { error: recordError } = await admin.from("one_time_emails")
      .update(record).eq("campaign", id).eq("email", person.email);

    if (result.ok) sent++;
    else if (result.refused) failed++;
    if (recordError) {
      stopped = `couldn't record the last email, so its row still says sending: ${recordError.message}`;
      break;
    }
    if (!result.ok && result.stop) {
      stopped = result.refused ? result.error : `unsure whether the last email went out: ${result.error}`;
      break;
    }
    await sleep(PAUSE_MS);
  }

  // Counting must not hide what was sent.
  const counts = await audience(admin, id, only).then(({ people: _people, ...c }) => c)
    .catch((e) => ({ count_error: message(e) }));
  return { ok: stopped === null && failed === 0, mode: "send", campaign: id, sent_this_run: sent, failed_this_run: failed, stopped, ...counts };
}

/** Who is left, and what has been sent. Reads only. */
async function audience(admin: SupabaseClient, id: string, only: string[] | null = null) {
  const everyone = await readAll<Recipient>((from, to) =>
    admin.rpc("one_time_email_audience", { p_campaign: id }).order("email").range(from, to));
  const rows = await readAll<{ email: string; status: string }>((from, to) =>
    admin.from("one_time_emails").select("email, status").eq("campaign", id).order("email").range(from, to));

  const status = new Map(rows.map((r) => [r.email, r.status]));
  const people = everyone.filter((p) => (!only || only.includes(p.email)) && (status.get(p.email) ?? "failed") === "failed");
  const byGroup: Record<string, number> = {};
  for (const p of people) {
    const group = p.onboarded ? p.role ?? "unknown" : "unfinished sign-up";
    byGroup[group] = (byGroup[group] ?? 0) + 1;
  }
  const count = (s: string) => rows.filter((r) => r.status === s).length;
  return {
    remaining: people.length,
    remaining_by_group: byGroup,
    already_sent: count("sent"),
    failed_will_retry: count("failed"),
    unsure: count("sending"),
    people,
  };
}

async function readAll<T>(
  page: (from: number, to: number) => PromiseLike<{ data: unknown; error: { message: string } | null }>,
): Promise<T[]> {
  const all: T[] = [];
  for (let from = 0; ; from += 1000) {
    const { data, error } = await page(from, from + 999);
    if (error) throw new Error(`${error.message} (has one_time_emails.sql been run?)`);
    const rows = (data ?? []) as T[];
    all.push(...rows);
    if (rows.length < 1000) return all;
  }
}

type SendResult =
  | { ok: true; id: string | null }
  /** refused: it certainly didn't go out. stop: the next one would fare no better. */
  | { ok: false; refused: boolean; stop: boolean; error: string };

async function send(
  to: string,
  email: Email,
  links: UnsubscribeLinks | null,
  idempotencyKey: string | null,
): Promise<SendResult> {
  const replyTo = (Deno.env.get("BUG_REPORT_TO") ?? "").split(",")[0].trim();
  for (let attempt = 0; ; attempt++) {
    let res: Response;
    let body: string;
    try {
      res = await fetch("https://api.resend.com/emails", {
        method: "POST",
        headers: {
          Authorization: `Bearer ${Deno.env.get("RESEND_API_KEY")}`,
          "Content-Type": "application/json",
          ...(idempotencyKey ? { "Idempotency-Key": idempotencyKey } : {}),
        },
        body: JSON.stringify({
          from: Deno.env.get("BUG_REPORT_FROM"),
          to: [to],
          subject: email.subject,
          text: email.text,
          html: email.html,
          ...(replyTo ? { reply_to: replyTo } : {}),
          // Gmail and Apple Mail show their own Unsubscribe button from these.
          ...(links
            ? {
              headers: {
                "List-Unsubscribe": `<${links.oneClick}>`,
                "List-Unsubscribe-Post": "List-Unsubscribe=One-Click",
              },
            }
            : {}),
        }),
      });
      body = await res.text();
    } catch (e) {
      return { ok: false, refused: false, stop: true, error: `network: ${message(e)}` };
    }
    if (res.ok) return { ok: true, id: resendId(body) };
    // Too many a second is worth waiting out; a used-up quota isn't.
    if (res.status === 429 && body.includes("rate_limit") && attempt < 3) {
      await sleep(2000);
      continue;
    }
    // 400 and 422 are about this one email. Anything else (the key, the
    // domain, the quota) would stop everyone after it too.
    // A 409 means Resend has seen this person's key before, so it may be out.
    return {
      ok: false,
      refused: res.status < 500 && res.status !== 409,
      stop: res.status !== 400 && res.status !== 422,
      error: `Resend ${res.status}: ${body.slice(0, 300)}`,
    };
  }
}

/** Accepted is accepted, even if the answer can't be read. */
function resendId(body: string): string | null {
  try {
    return JSON.parse(body)?.id ?? null;
  } catch {
    return null;
  }
}

function storeLinks(): { appStore: string | null; googlePlay: string | null } {
  const apple = (Deno.env.get("APP_STORE_URL") ?? "").trim();
  const google = (Deno.env.get("PLAY_STORE_URL") ?? "").trim();
  return {
    appStore: apple.startsWith("https://apps.apple.com/") ? apple : null,
    googlePlay: google.startsWith("https://play.google.com/") ? google : null,
  };
}

function sleep(ms: number) {
  return new Promise((r) => setTimeout(r, ms));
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
  return new Response(JSON.stringify(body, null, 2), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
