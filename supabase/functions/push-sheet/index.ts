// push-sheet — sends the pushes organizers write in a Google Sheet.
//
// The sheet (first tab, row 1 is headers):
//   A Date     e.g. 1/20/2027
//   B Time     e.g. 9:00 AM (Pacific)
//   C Who      Everyone, or any of: Participants, Volunteers, Experts,
//              Parents, Admins, or a discipline (TechVerse, BioSphere…),
//              separated by commas
//   D Title    the push's first line
//   E Message  the text under it
// Title and Message can say {first name} or {name}.
//
// A cron job calls this every 5 minutes (push_switch_and_sheet.sql). A row
// goes out once its time has passed, if that was within the last hour, as a
// bell note for everyone it reaches, which the push trigger then sends. Each
// time + Who sends once. A row with a Title and Message whose Date, Time or
// Who can't be read puts one "Problem with the push sheet" notice in each
// admin's bell, kept current, and removed once every row reads.
//
// Secrets: PUSH_WEBHOOK_SECRET (as send-push), PUSH_SHEET_ID, and the
// GOOGLE_SERVICE_ACCOUNT_EMAIL / GOOGLE_PRIVATE_KEY that sync-allowlist uses.
// Share the sheet (Viewer) with that service account. Deploy with
// --no-verify-jwt; this checks the secret itself.

import { createClient, type SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";

const SEND_WINDOW_MS = 60 * 60 * 1000;
const NOTICE_TITLE = "Problem with the push sheet";
const TZ = "America/Los_Angeles";

const ROLES: Record<string, string> = {
  participant: "participant",
  participants: "participant",
  volunteer: "volunteer",
  volunteers: "volunteer",
  expert: "expert",
  experts: "expert",
  parent: "parentSpectator",
  parents: "parentSpectator",
  spectator: "parentSpectator",
  spectators: "parentSpectator",
  "parent spectators": "parentSpectator",
  "parents and spectators": "parentSpectator",
  admin: "admin",
  admins: "admin",
};
const EVERYONE = new Set(["everyone", "everybody", "all"]);

type Audience = { everyone: boolean; roles: string[]; disciplines: string[]; label: string };

Deno.serve(async (req) => {
  const secret = Deno.env.get("PUSH_WEBHOOK_SECRET");
  if (!secret || !sameText(req.headers.get("x-push-secret") ?? "", secret)) {
    return json({ ok: false, error: "unauthorized" }, 401);
  }
  try {
    const sheetId = Deno.env.get("PUSH_SHEET_ID");
    if (!sheetId) return json({ ok: true, skipped: "PUSH_SHEET_ID not set" });

    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    const { data: discRows, error: discError } = await supabase
      .from("disciplines").select("id, name");
    if (discError) throw new Error(`Reading disciplines failed: ${discError.message}`);
    const disciplines = new Map<string, string>();
    for (const d of discRows ?? []) {
      disciplines.set(String(d.id).toLowerCase(), d.id);
      disciplines.set(String(d.name).toLowerCase(), d.id);
    }

    const rows = await readSheet(await getAccessToken(), sheetId);
    const now = Date.now();
    const problems: string[] = [];
    const sent: { row: number; recipients: number }[] = [];

    for (let i = 1; i < rows.length; i++) {
      const rowNo = i + 1;
      const [dateCell, timeCell, whoCell, titleCell, messageCell] = rows[i];
      const title = text(titleCell);
      const message = text(messageCell);
      // A row without both a Title and a Message is still being written.
      if (!title || !message) continue;

      const day = parseDate(dateCell, now);
      if (!day) {
        problems.push(`Row ${rowNo}: can't read the date "${text(dateCell)}". Write it like 1/20/2027.`);
        continue;
      }
      const time = parseTime(timeCell);
      if (!time) {
        problems.push(`Row ${rowNo}: can't read the time "${text(timeCell)}". Write it like 9:00 AM.`);
        continue;
      }
      const sendAt = pacificToUtc(day.y, day.m, day.d, time.h, time.min);
      // Long past: never sent, and not worth flagging.
      if (now - sendAt > SEND_WINDOW_MS) continue;

      const audience = parseWho(whoCell, disciplines);
      if (typeof audience === "string") {
        problems.push(`Row ${rowNo}: ${audience}`);
        continue;
      }
      if (sendAt > now) continue;

      const key = `${new Date(sendAt).toISOString()}|${audience.label}`;
      const { data, error } = await supabase.rpc("send_sheet_push", {
        p_key: key,
        p_send_at: new Date(sendAt).toISOString(),
        p_audience: audience.label,
        p_everyone: audience.everyone,
        p_roles: audience.roles,
        p_disciplines: audience.disciplines,
        p_title: title,
        p_body: message,
      });
      if (error) throw new Error(`Sending row ${rowNo} failed: ${error.message}`);
      if (data !== null) sent.push({ row: rowNo, recipients: data as number });
    }

    const noticeError = await refreshNotice(supabase, problems).catch((e) => {
      console.error(e);
      return e instanceof Error ? e.message : String(e);
    });
    return json({ ok: true, sent, problems: problems.length, notice_error: noticeError ?? null });
  } catch (e) {
    console.error(e);
    return json({ ok: false, error: e instanceof Error ? e.message : String(e) }, 500);
  }
});

// ---- Reading the sheet -----------------------------------------------------

async function readSheet(token: string, sheetId: string): Promise<unknown[][]> {
  // Unformatted, so a cell formatted as a date or time comes back as a number
  // that means one thing, not as whatever the sheet's locale shows.
  const url = `https://sheets.googleapis.com/v4/spreadsheets/${sheetId}/values/${
    encodeURIComponent("A:E")
  }?valueRenderOption=UNFORMATTED_VALUE&dateTimeRenderOption=SERIAL_NUMBER`;
  const res = await fetch(url, { headers: { Authorization: `Bearer ${token}` } });
  if (!res.ok) throw new Error(`Reading the push sheet failed: ${res.status} ${await res.text()}`);
  return (await res.json()).values ?? [];
}

function text(cell: unknown): string {
  return cell === undefined || cell === null ? "" : String(cell).trim();
}

const MONTHS = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"];

/// 1/20/2027, 2027-01-20, Jan 20 2027, January 20, 2027, or a date cell.
/// Without a year (1/20): the next 1/20 from today.
function parseDate(cell: unknown, now: number): { y: number; m: number; d: number } | null {
  if (typeof cell === "number") {
    const t = new Date(Date.UTC(1899, 11, 30) + Math.floor(cell) * 86400000);
    return { y: t.getUTCFullYear(), m: t.getUTCMonth() + 1, d: t.getUTCDate() };
  }
  const s = text(cell).toLowerCase().replace(/,/g, " ").replace(/\s+/g, " ").trim();
  if (!s) return null;
  let y: number | undefined, m: number | undefined, d: number | undefined;
  let match;
  if ((match = s.match(/^(\d{4})-(\d{1,2})-(\d{1,2})$/))) {
    [y, m, d] = [+match[1], +match[2], +match[3]];
  } else if ((match = s.match(/^(\d{1,2})\/(\d{1,2})(?:\/(\d{2,4}))?$/))) {
    [m, d] = [+match[1], +match[2]];
    if (match[3]) y = match[3].length === 2 ? 2000 + +match[3] : +match[3];
  } else if ((match = s.match(/^(?:[a-z]+ )?([a-z]{3})[a-z]* (\d{1,2})(?: (\d{4}))?$/))) {
    const mi = MONTHS.indexOf(match[1]);
    if (mi < 0) return null;
    [m, d] = [mi + 1, +match[2]];
    if (match[3]) y = +match[3];
  } else {
    return null;
  }
  if (!m || !d || m > 12 || d > 31) return null;
  if (y === undefined) {
    const today = new Date(now);
    y = today.getUTCFullYear();
    if (Date.UTC(y, m - 1, d) < Date.UTC(y, today.getUTCMonth(), today.getUTCDate())) y++;
  }
  const check = new Date(Date.UTC(y, m - 1, d));
  if (check.getUTCMonth() !== m - 1) return null; // 2/30 and the like
  return { y, m, d };
}

/// 9:00 AM, 9 AM, 9am, 9:30pm, 21:00, noon, or a time cell.
function parseTime(cell: unknown): { h: number; min: number } | null {
  if (typeof cell === "number") {
    const minutes = Math.round((cell - Math.floor(cell)) * 24 * 60) % (24 * 60);
    return { h: Math.floor(minutes / 60), min: minutes % 60 };
  }
  const s = text(cell).toLowerCase().replace(/\./g, "").replace(/\s+/g, "");
  if (s === "noon") return { h: 12, min: 0 };
  if (s === "midnight") return { h: 0, min: 0 };
  const match = s.match(/^(\d{1,2})(?::(\d{2}))?(?::\d{2})?(am|pm)?$/);
  if (!match) return null;
  let h = +match[1];
  const min = match[2] ? +match[2] : 0;
  const ampm = match[3];
  if (!ampm && !match[2]) return null; // "9" alone could be either
  if (ampm) {
    if (h < 1 || h > 12) return null;
    if (ampm === "am" && h === 12) h = 0;
    if (ampm === "pm" && h !== 12) h += 12;
  }
  if (h > 23 || min > 59) return null;
  return { h, min };
}

/// Pacific wall time → UTC milliseconds (handles daylight saving).
function pacificToUtc(y: number, m: number, d: number, h: number, min: number): number {
  const guess = Date.UTC(y, m - 1, d, h, min);
  const offset = (t: number) => {
    const parts = Object.fromEntries(
      new Intl.DateTimeFormat("en-US", {
        timeZone: TZ, hourCycle: "h23",
        year: "numeric", month: "2-digit", day: "2-digit",
        hour: "2-digit", minute: "2-digit",
      }).formatToParts(new Date(t)).map((p) => [p.type, p.value]),
    );
    const asUtc = Date.UTC(+parts.year, +parts.month - 1, +parts.day, +parts.hour, +parts.minute);
    return asUtc - t;
  };
  let utc = guess - offset(guess);
  utc = guess - offset(utc);
  return utc;
}

function parseWho(cell: unknown, disciplines: Map<string, string>): Audience | string {
  const parts = text(cell).split(/[,;]|\band\b|&|\//i).map((p) => p.trim().toLowerCase()).filter(Boolean);
  if (parts.length === 0) {
    return 'Who is empty. Write Everyone, a role like Participants, or a discipline like TechVerse.';
  }
  const roles = new Set<string>();
  const discs = new Set<string>();
  let everyone = false;
  for (const p of parts) {
    if (EVERYONE.has(p)) everyone = true;
    else if (ROLES[p]) roles.add(ROLES[p]);
    else if (disciplines.has(p)) discs.add(disciplines.get(p)!);
    else {
      return `Who says "${p}", which isn't Everyone, a role (Participants, Volunteers, Experts, Parents, Admins) or a discipline.`;
    }
  }
  const label = everyone ? "everyone" : [...[...roles].sort(), ...[...discs].sort()].join(",");
  return { everyone, roles: [...roles], disciplines: [...discs], label };
}

// ---- The admins' notice (same pattern as sync-allowlist's sheet notice) ----

async function refreshNotice(supabase: SupabaseClient, lines: string[]) {
  const fail = (what: string, error: { message?: string }) =>
    new Error(`Push sheet notice ${what} failed: ${error.message ?? JSON.stringify(error)}`);
  if (lines.length === 0) {
    const { error } = await supabase.from("announcements").delete()
      .eq("title", NOTICE_TITLE).eq("audience", "Personal");
    if (error) throw fail("cleanup", error);
    return;
  }

  const body = [...lines, "These won't go out until the row is fixed or deleted."].join("\n\n");
  const { data: existing, error: readError } = await supabase
    .from("announcements").select("body, target_user_id")
    .eq("title", NOTICE_TITLE).eq("audience", "Personal");
  if (readError) throw fail("read", readError);

  if (existing && existing.some((n) => n.body !== body)) {
    const { error } = await supabase.from("announcements").update({ body })
      .eq("title", NOTICE_TITLE).eq("audience", "Personal");
    if (error) throw fail("update", error);
  }

  const { data: admins, error: adminsError } = await supabase
    .from("profiles").select("id").eq("role", "admin");
  if (adminsError) throw fail("admin lookup", adminsError);
  const have = new Set((existing ?? []).map((n) => n.target_user_id));
  const missing = (admins ?? []).filter((a) => !have.has(a.id));
  if (missing.length === 0) return;

  const { error } = await supabase.from("announcements").insert(
    missing.map((a) => ({
      title: NOTICE_TITLE,
      body,
      author: "Emerald Summit",
      audience: "Personal",
      pinned: false,
      target_user_id: a.id,
    })),
  );
  if (error) throw fail("post", error);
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

async function getAccessToken(): Promise<string> {
  const email = Deno.env.get("GOOGLE_SERVICE_ACCOUNT_EMAIL")!;
  const pem = (Deno.env.get("GOOGLE_PRIVATE_KEY") ?? "").replace(/\\n/g, "\n");
  const now = Math.floor(Date.now() / 1000);
  const enc = new TextEncoder();
  const header = base64url(enc.encode(JSON.stringify({ alg: "RS256", typ: "JWT" })));
  const claim = base64url(enc.encode(JSON.stringify({
    iss: email,
    scope: "https://www.googleapis.com/auth/spreadsheets.readonly",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  })));
  const signingInput = `${header}.${claim}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToPkcs8(pem),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = new Uint8Array(
    await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, enc.encode(signingInput)),
  );
  const res = await fetch("https://oauth2.googleapis.com/token", {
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
