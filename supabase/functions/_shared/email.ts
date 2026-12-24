// The Summit's email design: a white card on pale green, a green button, and
// small grey print with Unsubscribe at the bottom. Every email the app sends
// is built from this file. EMAIL_TEMPLATE.html at the repo root is the same
// design as a page to copy and paste; README, "Email design", has the rules.
//
// lib/models/broadcast.dart and the website's src/models/broadcast.ts copy
// CARD_OPEN, EVERYONE_FOOTER and CARD_CLOSE for their previews, and
// test/broadcast_test.dart checks the app's copy and the template. Change them together.
//
// Mail apps ignore most style sheets, so every style is on its own tag.

export const GREEN = "#0C7A55"; // buttons and links
export const PALE_GREEN = "#EEF5F1"; // behind the card, and shaded boxes
export const GREY = "#5b6b63"; // small print

/** Who we are and where, at the bottom of every email. Resend and US law ask for it on bulk email. */
export const SENDER = "Emerald High School Academic Foundation";
export const ADDRESS = "4101 Dublin Blvd, Ste F323, Dublin, CA 94568";

export const CARD_OPEN = `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head><body style="margin:0;background:#EEF5F1">
  <div style="font-family:-apple-system,Segoe UI,Roboto,Helvetica,Arial,sans-serif;color:#16211C;font-size:16px;line-height:1.5;max-width:560px;margin:0 auto;padding:32px 24px;background:#ffffff">
    `;

export const CARD_CLOSE = `
  </div>
</body></html>`;

/** The small print on an email to everyone. {unsubscribe} becomes each person's link. */
export const EVERYONE_FOOTER = `
    <p style="margin:32px 0 0;color:#5b6b63;font-size:13px">You're getting this email because you have an Emerald Summit '27 account.<br><a href="{unsubscribe}" style="color:#5b6b63;text-decoration:underline">Unsubscribe</a><br>Emerald High School Academic Foundation<br>4101 Dublin Blvd, Ste F323, Dublin, CA 94568</p>`;

/** For pasted HTML with an {unsubscribe} link of its own but no address. */
export const ADDRESS_FOOTER = `
    <p style="margin:32px 0 0;color:#5b6b63;font-size:13px">Emerald High School Academic Foundation<br>4101 Dublin Blvd, Ste F323, Dublin, CA 94568</p>`;

/**
 * A whole email. [reason] is the small print saying why they got it.
 * [unsubscribe] is their link. Send a notification and one-time emails must
 * have one. Leave it out only for an email someone just asked for, like a copy
 * of their report, or one that goes with the bell (a Summit announcement, a
 * notice, their schedule): those still arrive with Email updates off. [noLink] stands in for a missing link.
 */
export function emailHtml(
  bodyHtml: string,
  { reason, unsubscribe, noLink }: { reason: string; unsubscribe?: string | null; noLink?: string },
): string {
  const last = unsubscribe
    ? `<br><a href="${esc(unsubscribe)}" style="color:${GREY};text-decoration:underline">Unsubscribe</a>`
    : noLink ? `<br>${esc(noLink)}` : "";
  return `${CARD_OPEN}${bodyHtml}
    <p style="margin:32px 0 0;color:${GREY};font-size:13px">${esc(reason)}${last}<br>${SENDER}<br>${ADDRESS}</p>${CARD_CLOSE}`;
}

export function para(text: string): string {
  return `<p style="margin:0 0 16px">${esc(text)}</p>`;
}

export function button(href: string, label: string): string {
  return `<a href="${esc(href)}" style="display:inline-block;background:${GREEN};color:#ffffff;text-decoration:none;font-weight:600;padding:12px 20px;border-radius:8px;margin:0 8px 8px 0">${esc(label)}</a>`;
}

export function link(href: string, label: string): string {
  return `<a href="${esc(href)}" style="color:${GREEN}">${esc(label)}</a>`;
}

export function list(items: string[]): string {
  return `<ul style="margin:0 0 20px;padding-left:20px">${items.map((l) => `<li style="margin:0 0 6px">${esc(l)}</li>`).join("")}</ul>`;
}

export function esc(v: unknown): string {
  return String(v ?? "").replace(/[&<>"']/g, (c) =>
    ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!);
}

/**
 * {first name} and {name}, like a push's (private.fill_name in
 * supabase/push_switch.sql): the first word of the full name, or
 * all of it. With no name on file the placeholder goes, along with the space
 * before it, so "Hi {first name}," becomes "Hi,".
 */
export function fillName(text: string, fullName: string | null | undefined): string {
  const full = (fullName ?? "").trim().replace(/\s+/g, " ");
  if (!full) return text.replace(/\s*\{\s*(first\s*)?name\s*\}/gi, "");
  const first = full.split(" ")[0];
  // Functions, so a "$" in a name is taken as it is.
  return text
    .replace(/\{\s*first\s*name\s*\}/gi, () => first)
    .replace(/\{\s*name\s*\}/gi, () => full);
}
