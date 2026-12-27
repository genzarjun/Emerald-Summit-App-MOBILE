// The words of the email EAF gets when someone deletes their account.

import { emailHtml, esc, GREY, para } from "../_shared/email.ts";

export interface DeletedAccount {
  id: string;
  full_name: string | null;
  email: string;
  phone: string | null;
  role: string | null;
  /** They ticked "I'm interested in future EAF programs". */
  future_programs: boolean;
  deleted_at: string;
}

/** The privacy policy's promise. */
export const REMOVE_WITHIN_DAYS = 30;

const ROLES: Record<string, string> = {
  participant: "Participant",
  expert: "Expert",
  parentSpectator: "Spectator",
  volunteer: "Volunteer",
  admin: "Organizer",
};

export function renderDeletedAccount(a: DeletedAccount): { subject: string; html: string; text: string } {
  const who = a.full_name ?? a.email;
  const deleted = new Date(a.deleted_at);
  const due = new Date(deleted.getTime() + REMOVE_WITHIN_DAYS * 24 * 60 * 60 * 1000);

  const said = a.future_programs
    ? `${who} deleted their Emerald Summit account on ${day(deleted)} and ticked “I'm interested in future EAF programs.”`
    : `${who} deleted their Emerald Summit account on ${day(deleted)} and did not ask to hear about future EAF programs.`;
  const todo = a.future_programs
    ? "Keep them on EAF's contact list. If they aren't on it yet, add them."
    : `If they are on EAF's contact list, take them off by ${day(due)}. Then delete this email.`;

  const rows: [string, string][] = [
    ["Name", a.full_name ?? "None given"],
    ["Email", a.email],
    ...(a.phone ? [["Mobile number", a.phone] as [string, string]] : []),
    ...(a.role ? [["Role", ROLES[a.role] ?? a.role] as [string, string]] : []),
  ];
  const reason = "This goes to EAF each time someone deletes their Emerald Summit '27 account.";

  return {
    subject: a.future_programs ? `Keep on the contact list: ${who}` : `Take off the contact list: ${who}`,
    html: emailHtml(
      `${para(said)}<p style="margin:0 0 16px"><b>${esc(todo)}</b></p>
    <table style="border-collapse:collapse;font-size:15px">
      ${rows.map(([k, v]) => `<tr><td style="padding:4px 16px 4px 0;color:${GREY};vertical-align:top;white-space:nowrap">${esc(k)}</td><td style="padding:4px 0;word-break:break-word">${esc(v)}</td></tr>`).join("")}
    </table>`,
      { reason },
    ),
    text: [said, "", todo, "", ...rows.map(([k, v]) => `${k}: ${v}`), "", reason].join("\n"),
  };
}

function day(d: Date): string {
  return d.toLocaleDateString("en-US", {
    timeZone: "America/Los_Angeles",
    month: "long",
    day: "numeric",
    year: "numeric",
  });
}
