// The words of the emails that go with the bell. The design is
// ../_shared/email.ts (README, "Email design").

import { button, emailHtml, esc, fillName, GREEN, link, list, para } from "../_shared/email.ts";

const SITE = "https://emerald-summit.vercel.app";
const CONTACT = "support@ehsacademics.org"; // the same inbox Reply goes to
const TEAM = "The Emerald Summit '27 team";
const ACCOUNT = "You're getting this email because you have an Emerald Summit '27 account.";
const PERSONAL = "You're getting this email because it's about your own Emerald Summit '27 account or tracks.";

export interface Track {
  title: string;
  start: string; // "09:30"
  end: string | null;
  room: string | null;
  as: string; // participant, spectator, expert or manager
}

export interface Item {
  kind: "post" | "notice" | "schedule";
  title: string;
  body: string;
  author?: string | null;
  discipline?: string | null; // null for a post to everyone
  attachments?: { name?: string; url?: string }[] | null;
  schedule_date?: string | null; // "2027-01-23"
  schedule?: Track[] | null;
}

export interface Email {
  subject: string;
  html: string;
  text: string;
}

/**
 * Posts are news to many people, so they need an Unsubscribe link. Notices and
 * the schedule are about the person's own day: they have none, and go out even
 * with Email updates off.
 */
export function needsUnsubscribe(items: Item[]): boolean {
  return items.some((i) => i.kind === "post");
}

/**
 * One email from one post, one schedule, or one or more notices.
 * [unsubscribe] is the person's link when needsUnsubscribe says so, else null.
 */
export function renderEmail(items: Item[], fullName: string | null, unsubscribe: string | null): Email {
  const first = items[0];
  if (first.kind === "post") {
    if (!unsubscribe) throw new Error("a post needs an unsubscribe link");
    return postEmail(first, fullName, unsubscribe);
  }
  if (first.kind === "schedule") return scheduleEmail(first, fullName);
  return noticesEmail(items, fullName);
}

function postEmail(p: Item, fullName: string | null, unsubscribe: string): Email {
  const intro = `${(p.author ?? "").trim() || "An organizer"} posted to ${p.discipline ?? "everyone"}:`;
  const files = (p.attachments ?? []).filter((a) => /^https:\/\//.test(a.url ?? ""));
  const fileName = (a: { name?: string }) => a.name?.trim() || "Attachment";
  return build({
    subject: oneLine(p.title),
    fullName,
    unsubscribe,
    reason: ACCOUNT,
    html: [
      para(intro),
      `<p style="margin:0 0 16px;font-size:18px;font-weight:600">${esc(p.title.trim())}</p>`,
      prose(p.body),
      ...(files.length
        ? [`<p style="margin:0 0 16px">Attached: ${files.map((a) => link(a.url!, fileName(a))).join(", ")}</p>`]
        : []),
    ],
    text: [intro, p.title.trim(), p.body.trim(), ...files.map((a) => `${fileName(a)}: ${a.url}`)],
    button: { href: `${SITE}/announcements`, label: "See the post" },
  });
}

function noticesEmail(items: Item[], fullName: string | null): Email {
  const one = items.length === 1;
  return build({
    subject: one ? oneLine(items[0].title) : `${items.length} updates for Emerald Summit '27`,
    fullName,
    reason: PERSONAL,
    html: items.flatMap((n) => [
      ...(one ? [] : [`<p style="margin:0 0 4px;font-weight:600">${esc(n.title.trim())}</p>`]),
      prose(n.body),
    ]),
    text: items.map((n) => (one ? n.body.trim() : `${n.title.trim()}\n${n.body.trim()}`)),
    button: { href: `${SITE}/notifications`, label: "See your notifications" },
  });
}

const AS: Record<string, string> = {
  participant: "participating",
  spectator: "spectating",
  expert: "serving as an expert",
  manager: "managing",
};

function scheduleEmail(s: Item, fullName: string | null): Email {
  const day = new Date(`${s.schedule_date}T12:00:00Z`)
    .toLocaleDateString("en-US", { weekday: "long", month: "long", day: "numeric", timeZone: "UTC" });
  const intro = `Emerald Summit '27 is tomorrow, ${day}, at Emerald High School in Dublin. Here's your day:`;
  const lines = (s.schedule ?? []).map((t) => {
    const time = t.end ? `${clock(t.start)} to ${clock(t.end)}` : clock(t.start);
    return `${time}: ${t.title}${t.room ? `, ${t.room}` : ""}${AS[t.as] ? ` (${AS[t.as]})` : ""}`;
  });
  const after = "Times and rooms can still change, so check your schedule in the app or on the website before you go.";
  return build({
    subject: "Your schedule for tomorrow at Emerald Summit '27",
    fullName,
    reason: "You're getting this email because you have tracks on your Emerald Summit '27 schedule.",
    html: [para(intro), list(lines), para(after)],
    text: [intro, lines.map((l) => `- ${l}`).join("\n"), after],
    button: { href: `${SITE}/schedule`, label: "See your schedule" },
  });
}

function build(e: {
  subject: string;
  fullName: string | null;
  unsubscribe?: string;
  reason: string;
  html: string[];
  text: string[];
  button: { href: string; label: string };
}): Email {
  const hi = fillName("Hi {first name},", e.fullName);
  return {
    subject: e.subject,
    html: emailHtml(
      [
        para(hi),
        ...e.html,
        `<p style="margin:0 0 16px">${button(e.button.href, e.button.label)}</p>`,
        `<p style="margin:0 0 16px">Questions? Feel free to reach out at ${link(`mailto:${CONTACT}`, CONTACT)}</p>`,
        para(TEAM),
      ].join("\n    "),
      { reason: e.reason, unsubscribe: e.unsubscribe },
    ),
    text: [
      hi,
      ...e.text,
      `${e.button.label}: ${e.button.href}`,
      `Questions? Feel free to reach out at ${CONTACT}`,
      TEAM,
      e.unsubscribe ? `${e.reason}\nUnsubscribe: ${e.unsubscribe}` : e.reason,
    ].join("\n\n"),
  };
}

/** Plain text as paragraphs, with its line breaks and web links kept. */
function prose(text: string): string {
  return text.trim().split(/\n\s*\n/).filter((p) => p.trim()).map((p) =>
    `<p style="margin:0 0 16px">${linkify(p.trim()).replace(/\r?\n/g, "<br>")}</p>`
  ).join("\n    ");
}

function linkify(text: string): string {
  return text.split(/(https?:\/\/[^\s<>"]*[^\s<>"'.,;:!?)\]])/g)
    .map((part, i) =>
      i % 2 ? `<a href="${esc(part)}" style="color:${GREEN}">${esc(part)}</a>` : esc(part)
    ).join("");
}

function clock(time: string): string {
  const [h, m] = time.split(":").map(Number);
  return `${h % 12 || 12}:${String(m).padStart(2, "0")} ${h < 12 ? "AM" : "PM"}`;
}

/** A subject can't hold line breaks, and mail apps cut long ones anyway. */
function oneLine(text: string): string {
  const s = text.replace(/\s+/g, " ").trim();
  return s.length > 150 ? `${s.slice(0, 149).trimEnd()}…` : s || "A note from Emerald Summit '27";
}
