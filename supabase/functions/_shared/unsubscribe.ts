// The unsubscribe link in Summit emails: made by one-time-email, checked by
// email-unsubscribe. It carries the account's id and a signature only we can
// make, so nobody can switch off someone else's email by guessing. It never
// expires: old emails must keep working. Changing the EMAIL_LINK_SECRET
// secret breaks every link already sent.

const FUNCTION_URL = "https://dgrskmykbkvphnaasfzl.supabase.co/functions/v1/email-unsubscribe";
export const PAGE_URL = "https://emerald-summit.vercel.app/unsubscribe";

export function linkSecret(): string | null {
  return Deno.env.get("EMAIL_LINK_SECRET") || null;
}

async function sign(userId: string, secret: string): Promise<string> {
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const mac = await crypto.subtle.sign("HMAC", key, enc.encode(`unsubscribe:${userId.toLowerCase()}`));
  return Array.from(new Uint8Array(mac)).map((b) => b.toString(16).padStart(2, "0")).join("");
}

export interface UnsubscribeLinks {
  /** The website page the link in the email opens. */
  page: string;
  /** What Gmail and Apple Mail call for their own Unsubscribe button. */
  oneClick: string;
}

export async function unsubscribeLinks(userId: string, secret: string): Promise<UnsubscribeLinks> {
  const query = `u=${userId.toLowerCase()}&t=${await sign(userId, secret)}`;
  return { page: `${PAGE_URL}?${query}`, oneClick: `${FUNCTION_URL}?${query}` };
}

export async function validLink(userId: string, token: string, secret: string): Promise<boolean> {
  if (!/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(userId)) return false;
  const expected = await sign(userId, secret);
  if (token.length !== expected.length) return false;
  let diff = 0;
  for (let i = 0; i < expected.length; i++) diff |= token.charCodeAt(i) ^ expected.charCodeAt(i);
  return diff === 0;
}
