// What the one-time emails share: who a person is, {first name}, and the
// plain HTML card every email uses.

export interface Person {
  email: string;
  full_name: string | null;
  role: string | null;
  /** False when they made an account but never finished signing up. */
  onboarded: boolean;
  /** Their own unsubscribe page. Null only in a test to an address with no account. */
  unsubscribe: string | null;
}

export interface Email {
  subject: string;
  text: string;
  html: string;
}

/**
 * {first name} and {name}, like the push sheet's (private.fill_name in
 * supabase/push_switch_and_sheet.sql): the first word of the full name, or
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

export function esc(v: string): string {
  return v.replace(/[&<>"']/g, (c) =>
    ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!);
}

export function para(text: string): string {
  return `<p style="margin:0 0 16px">${esc(text)}</p>`;
}

export function button(href: string, label: string): string {
  return `<a href="${esc(href)}" style="display:inline-block;background:#0C7A55;color:#ffffff;text-decoration:none;font-weight:600;padding:12px 20px;border-radius:8px;margin:0 8px 8px 0">${esc(label)}</a>`;
}

/** The small print's last line in the plain text version. */
export function unsubscribeText(p: Person): string {
  return p.unsubscribe ? `Unsubscribe: ${p.unsubscribe}` : "Unsubscribe: (no account at this address, so no link)";
}

/** The white card, with small grey print and Unsubscribe at the bottom. */
export function card(bodyHtml: string, footer: string, p: Person): string {
  const unsubscribe = p.unsubscribe
    ? `<a href="${esc(p.unsubscribe)}" style="color:#5b6b63;text-decoration:underline">Unsubscribe</a>`
    : "Unsubscribe (no account at this address, so no link)";
  return `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head><body style="margin:0;background:#EEF5F1">
  <div style="font-family:-apple-system,Segoe UI,Roboto,Helvetica,Arial,sans-serif;color:#16211C;font-size:16px;line-height:1.5;max-width:560px;margin:0 auto;padding:32px 24px;background:#ffffff">
    ${bodyHtml}
    <p style="margin:32px 0 0;color:#5b6b63;font-size:13px">${esc(footer)}<br>${unsubscribe}</p>
  </div>
</body></html>`;
}
