// "pick-tracks": for people with an account and no tracks yet. This is the
// text that gets sent; ONE_TIME_EMAILS.md at the repo root copies it for
// review. Who gets it is decided in supabase/one_time_emails.sql.

import { button, fillName, link, para } from "../_shared/email.ts";
import { card, type Email, type Person, unsubscribeText } from "./shared.ts";

const SITE = "https://emerald-summit.vercel.app";

const CONTACT = "support@ehsacademics.org"; // the same inbox Reply goes to

const WELCOME =
  "We are thrilled to have you at the Emerald Summit '27! It's on Saturday, January 23, 2027 at Emerald High School in Dublin.";
const TRACKS = "There are more than 30 tracks across six disciplines.";
const SEATS = "You can mix tracks from any discipline. Each one has a limited number of seats.";

/** What picking a track means for their role, in the words the site uses. */
function howToJoin(role: string | null): string {
  if (role === "expert") return "Pick the ones you'd like to serve in as an expert.";
  if (role === "parentSpectator") return "Pick the ones you'd like to watch.";
  return "For each one you pick, choose to participate (take part in the activity) or spectate (watch, no project needed).";
}

export function pickTracksEmail(p: Person): Email {
  const hi = fillName("Hi {first name},", p.full_name);
  const copy = p.onboarded
    ? {
      subject: "Pick your tracks for Emerald Summit '27",
      before: [
        WELCOME,
        "You have an account on the Emerald Summit website, but you haven't picked any tracks yet. The tracks you pick become part of your schedule for the day.",
        `${TRACKS} ${howToJoin(p.role)} ${SEATS}`,
      ],
      link: `${SITE}/disciplines`,
      label: "Pick your tracks",
      after: "Open a track and choose Add to my day.",
      footer: "You're getting this email because your Emerald Summit '27 account has no tracks yet.",
    }
    : {
      subject: "Finish signing up for Emerald Summit '27",
      before: [
        WELCOME,
        "You started an Emerald Summit '27 account, but you haven't finished signing up.",
        `Sign in with this email address and answer the last few questions. Then you can pick your tracks, which become your schedule for the day. ${TRACKS}`,
      ],
      link: `${SITE}/home`,
      label: "Finish signing up",
      after: null,
      footer: "You're getting this email because you started an Emerald Summit '27 account with this address.",
    };

  const questions = `Questions? Feel free to reach out at ${CONTACT}`;
  const team = "The Emerald Summit '27 team";
  return {
    subject: copy.subject,
    text: [
      hi,
      ...copy.before,
      `${copy.label}: ${copy.link}`,
      ...(copy.after ? [copy.after] : []),
      questions,
      team,
      `${copy.footer}\n${unsubscribeText(p)}`,
    ].join("\n\n"),
    html: card(
      [
        para(hi),
        ...copy.before.map(para),
        `<p style="margin:0 0 16px">${button(copy.link, copy.label)}</p>`,
        ...(copy.after ? [para(copy.after)] : []),
        para(questions).replace(CONTACT, link(`mailto:${CONTACT}`, CONTACT)),
        para(team),
      ].join("\n    "),
      copy.footer,
      p,
    ),
  };
}
