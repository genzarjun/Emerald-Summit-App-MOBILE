// "app-launch": the app is out. PARKED (Dec 22, 2026) until the app is on
// the App Store. This is the text that gets sent; ONE_TIME_EMAILS.md at the
// repo root copies it for review.

import { button, card, type Email, esc, fillName, para, type Person, unsubscribeText } from "./shared.ts";

export interface StoreLinks {
  appStore: string;
  googlePlay: string;
}

const INTRO =
  "The Emerald Summit '27 app is now on the App Store and Google Play. Sign in with the same email you use on the website, and your profile and schedule are already there.";
const LIST = [
  "See your day: your sessions, their times and rooms, and a countdown to Saturday, January 23",
  "Browse every discipline and session, and sign up for more",
  "Read updates from the organizers, with a notification on your phone when something changes",
  "Show your check-in pass, the QR code the front desk scans when you arrive",
  "Ask Archie about the Summit, like where a session is or what to bring",
];
const CLOSE = ["See you at Emerald High on January 23.", "The Emerald Summit '27 team"];
const FOOTER =
  "You're getting this one-time email because you have an account on the Emerald Summit website. Questions? Reply to this email.";

export function appLaunchEmail(p: Person, links: StoreLinks): Email {
  const hi = fillName("Hi {first name},", p.full_name);
  return {
    subject: "The Emerald Summit '27 app is out",
    text: [
      hi,
      INTRO,
      ["In the app you can:", ...LIST.map((l) => `- ${l}`)].join("\n"),
      `iPhone: ${links.appStore}\nAndroid: ${links.googlePlay}`,
      ...CLOSE,
      `${FOOTER}\n${unsubscribeText(p)}`,
    ].join("\n\n"),
    html: card(
      [
        para(hi),
        para(INTRO),
        `<p style="margin:0 0 8px">In the app you can:</p>`,
        `<ul style="margin:0 0 20px;padding-left:20px">${LIST.map((l) => `<li style="margin:0 0 6px">${esc(l)}</li>`).join("")}</ul>`,
        `<p style="margin:0 0 16px">${button(links.appStore, "Get it on the App Store")}${button(links.googlePlay, "Get it on Google Play")}</p>`,
        ...CLOSE.map(para),
      ].join("\n    "),
      FOOTER,
      p,
    ),
  };
}
