// The email the team gets when someone reports a profile, a team project or a
// person (supabase/content_reports_setup.sql).

import { emailHtml, esc, GREY, link, para } from "../_shared/email.ts";

type Json = Record<string, unknown>;

export interface ContentReport {
  ticket_no: number;
  reporter_name: string;
  /** The reason, then what they wrote on the lines after it. */
  description: string;
  snapshot: Json;
  created_at: string;
}

const text = (v: unknown): string => (typeof v === "string" ? v.trim() : "");
const object = (v: unknown): Json => (v && typeof v === "object" && !Array.isArray(v) ? (v as Json) : {});

export function renderContentReport(r: ContentReport): { subject: string; html: string; text: string } {
  const snap = object(r.snapshot);
  const it = object(snap.reported);
  const email = text(object(snap.auth).email);
  const [reasonLine, ...more] = r.description.split("\n");
  const details = more.join("\n").trim();
  const type = text(it.type) || "Content";
  const name = text(it.name) || "No name";
  const members = (Array.isArray(it.members) ? it.members : []).map(object)
    .map((m) => `${text(m.name)}${m.is_owner === true ? " (owner)" : ""}`);

  const rows = ([
    ["Reported", `${type}: ${name}`],
    ["Reason", reasonLine],
    ["What they wrote", details],
    ["Project", type === "Team project" ? "" : text(it.project_name)],
    ["Track", text(it.track)],
    ["Team code", text(it.team_code)],
    ["Team members", members.join("\n")],
    ["Role", text(it.role)],
    ["Title", text(it.title)],
    ["Company", text(it.company)],
    ["Expertise", text(it.expertise)],
    ["About", text(it.bio)],
    ["LinkedIn", text(it.linkedin_url)],
    ["Reported by", [r.reporter_name, email && `(${email})`].filter(Boolean).join(" ")],
  ] as [string, string][]).filter(([, v]) => v);
  const photo = /^https:\/\//.test(text(it.photo_url)) ? text(it.photo_url) : "";

  const said = "Someone reported this in the Summit app or on the website. This is how it looked when they sent the report.";
  const todo = "Please look at it today. If it breaks the Code of Conduct, take it down or remove the person.";
  const privacy = "The person reported has not been told. Please don't tell them who reported it.";
  const reason = "This goes to the Emerald Summit '27 team for every report.";

  return {
    subject: `[Report #${r.ticket_no}] ${reasonLine}: ${name}`.replace(/\s+/g, " ").slice(0, 150),
    html: emailHtml(
      `<h2 style="margin:0 0 4px">Report #${r.ticket_no}</h2>
    <p style="margin:0 0 16px;color:${GREY};font-size:13px">${esc(new Date(r.created_at).toUTCString())}</p>
    ${para(said)}<p style="margin:0 0 16px"><b>${esc(todo)}</b> ${esc(privacy)}</p>
    <table style="border-collapse:collapse;width:100%;font-size:15px">
      ${rows.map(([k, v]) => `<tr><td style="padding:4px 16px 4px 0;color:${GREY};vertical-align:top;white-space:nowrap">${esc(k)}</td><td style="padding:4px 0;white-space:pre-wrap;word-break:break-word">${esc(v)}</td></tr>`).join("")}
    </table>${photo ? `<p style="margin:12px 0 0">${link(photo, "Open the photo")}</p>` : ""}`,
      { reason },
    ),
    text: [`Report #${r.ticket_no}`, "", said, "", `${todo} ${privacy}`, "",
      ...rows.map(([k, v]) => `${k}: ${v}`), ...(photo ? [`Photo: ${photo}`] : []), "", reason].join("\n"),
  };
}
