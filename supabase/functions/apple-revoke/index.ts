// Emerald Summit — apple-revoke Edge Function
//
// Apple requires an app with Sign in with Apple to end the connection when an
// account is deleted. The app calls this just before delete_my_account():
//   POST { code }  → { revoked: true | false }
// `code` is the one-time code from Apple's sheet. It is swapped for a refresh
// token, which is revoked. Nothing is stored or logged.
//
// Secrets: APPLE_KEY_ID and APPLE_PRIVATE_KEY (the .p8 file's text) from a
// Sign in with Apple key. APPLE_TEAM_ID and APPLE_CLIENT_ID have defaults.
// Deploy with --no-verify-jwt; it checks the caller's session itself.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const TEAM_ID = Deno.env.get("APPLE_TEAM_ID") ?? "VLP4K2U3Z4";
const CLIENT_ID = Deno.env.get("APPLE_CLIENT_ID") ?? "org.ehsacademics.summit";
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!);
  const { data, error } = await db.auth.getUser(token);
  if (error || !data?.user) return json({ error: "Sign in first." }, 401);

  const keyId = Deno.env.get("APPLE_KEY_ID");
  const pem = Deno.env.get("APPLE_PRIVATE_KEY");
  if (!keyId || !pem) return json({ error: "Not set up." }, 503);

  const body = await req.json().catch(() => ({}));
  if (typeof body?.code !== "string" || !body.code) return json({ error: "Expected { code }." }, 400);

  try {
    const secret = await clientSecret(keyId, pem);
    const swapped = await apple("token", { client_secret: secret, code: body.code, grant_type: "authorization_code" });
    const refresh = swapped.ok ? (await swapped.json()).refresh_token : null;
    if (!refresh) {
      console.error("apple-revoke: code not accepted", swapped.status);
      return json({ revoked: false });
    }
    const revoked = await apple("revoke", { client_secret: secret, token: refresh, token_type_hint: "refresh_token" });
    if (!revoked.ok) console.error("apple-revoke: revoke failed", revoked.status);
    return json({ revoked: revoked.ok });
  } catch (e) {
    console.error("apple-revoke:", e instanceof Error ? e.message : "failed");
    return json({ revoked: false });
  }
});

function apple(path: "token" | "revoke", params: Record<string, string>): Promise<Response> {
  return fetch(`https://appleid.apple.com/auth/${path}`, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ client_id: CLIENT_ID, ...params }),
  });
}

/** The short-lived token Apple takes as the app's password, signed with our key. */
export async function clientSecret(keyId: string, pem: string): Promise<string> {
  const der = Uint8Array.from(
    atob(pem.replace(/\\n/g, "").replace(/-----[^-]+-----/g, "").replace(/\s+/g, "")),
    (c) => c.charCodeAt(0),
  );
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const now = Math.floor(Date.now() / 1000);
  const text = `${b64(JSON.stringify({ alg: "ES256", kid: keyId }))}.${
    b64(JSON.stringify({ iss: TEAM_ID, iat: now, exp: now + 300, aud: "https://appleid.apple.com", sub: CLIENT_ID }))
  }`;
  const sig = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(text));
  return `${text}.${b64(new Uint8Array(sig))}`;
}

function b64(v: string | Uint8Array): string {
  const bytes = typeof v === "string" ? new TextEncoder().encode(v) : v;
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });
}
