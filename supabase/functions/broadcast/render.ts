// Fills in an admin's pasted HTML for one person. The app's preview does the
// same in lib/models/broadcast.dart and the website's in
// src/models/broadcast.ts; test/broadcast_test.dart checks that the app's
// copy of the design matches, so change all three together.

import { CARD_CLOSE, CARD_OPEN, esc, EVERYONE_FOOTER, fillName } from "../_shared/email.ts";

/** Added to a whole page that has no {unsubscribe} link. */
export const FOOTER =
  `<div style="max-width:560px;margin:0 auto;padding:16px 24px 32px;font-family:-apple-system,Segoe UI,Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:1.5;color:#5b6b63">You're getting this email because you have an Emerald Summit '27 account.<br><a href="{unsubscribe}" style="color:#5b6b63;text-decoration:underline">Unsubscribe</a></div>`;

const PLACEHOLDER = /\{\s*unsubscribe\s*\}/gi;
const WHOLE_PAGE = /<(!doctype|html|head|body)[\s>]/i;

/**
 * {first name} and {name} are filled in, and {unsubscribe} becomes the
 * person's link. A whole page keeps its own design, and anything less goes in
 * the Summit's. Without {unsubscribe}, a footer with the link is added.
 */
export function renderHtml(html: string, fullName: string | null, unsubscribe: string): string {
  const hasLink = html.search(PLACEHOLDER) >= 0;
  let out = html;
  if (!WHOLE_PAGE.test(html)) {
    out = CARD_OPEN + html + (hasLink ? "" : EVERYONE_FOOTER) + CARD_CLOSE;
  } else if (!hasLink) {
    const end = out.toLowerCase().lastIndexOf("</body>");
    out = end < 0 ? out + FOOTER : out.slice(0, end) + FOOTER + out.slice(end);
  }
  return fillName(out, fullName ? esc(fullName) : null).replace(PLACEHOLDER, () => esc(unsubscribe));
}
