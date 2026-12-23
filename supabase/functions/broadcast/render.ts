// Fills in an admin's pasted HTML for one person. The app's preview does the
// same in lib/models/broadcast.dart; test/broadcast_test.dart checks that the
// footer matches, so change both together.

import { esc, fillName } from "../one-time-email/shared.ts";

export const FOOTER =
  `<div style="max-width:560px;margin:0 auto;padding:16px 24px 32px;font-family:-apple-system,Segoe UI,Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:1.5;color:#5b6b63">You're getting this email because you have an Emerald Summit '27 account.<br><a href="{unsubscribe}" style="color:#5b6b63;text-decoration:underline">Unsubscribe</a></div>`;

const PLACEHOLDER = /\{\s*unsubscribe\s*\}/gi;

/**
 * {first name} and {name} are filled in, and {unsubscribe} becomes the
 * person's link. HTML without {unsubscribe} gets FOOTER at the end.
 */
export function renderHtml(html: string, fullName: string | null, unsubscribe: string): string {
  let out = html;
  if (out.search(PLACEHOLDER) < 0) {
    const end = out.toLowerCase().lastIndexOf("</body>");
    out = end < 0 ? out + FOOTER : out.slice(0, end) + FOOTER + out.slice(end);
  }
  return fillName(out, fullName ? esc(fullName) : null).replace(PLACEHOLDER, () => esc(unsubscribe));
}
