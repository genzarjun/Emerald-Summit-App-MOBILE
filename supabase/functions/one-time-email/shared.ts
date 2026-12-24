// What the one-time emails share: who a person is, and their small print.
// The design is ../_shared/email.ts.

import { ADDRESS, emailHtml, SENDER } from "../_shared/email.ts";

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

const NO_LINK = "(no account at this address, so no link)";

/** The end of the small print in the plain text version. */
export function unsubscribeText(p: Person): string {
  return `Unsubscribe: ${p.unsubscribe ?? NO_LINK}\n${SENDER}\n${ADDRESS}`;
}

export function card(bodyHtml: string, reason: string, p: Person): string {
  return emailHtml(bodyHtml, { reason, unsubscribe: p.unsubscribe, noLink: `Unsubscribe ${NO_LINK}` });
}
