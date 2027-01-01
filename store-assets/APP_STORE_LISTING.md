# App Store listing

Copy each box into App Store Connect. Lengths are within Apple's limits.
Keep the privacy answers in step with the policy
(`src/models/privacy.ts` in the website).

## App information

| Field | Value |
| --- | --- |
| Name | Emerald Summit |
| Subtitle | Plan your STEAM+ Summit day |
| Primary category | Education |
| Price | Free, no in-app purchases |
| Where it is sold | United States |
| Copyright | 2026 Emerald High School Academic Foundation |
| Privacy Policy URL | https://emerald-summit.vercel.app/privacy |
| Support URL | https://emerald-summit.vercel.app |
| Marketing URL | https://emeraldsummit.ehsacademics.org |
| Made for Kids | No |
| Content rights | Yes, it has third-party content, and we have the rights to it (experts send us their own bios and headshots) |

## Promotional text

```text
Emerald Summit is Saturday, January 23, 2027 at Emerald High School in Dublin, California. Pick your tracks, save your seat and get your check-in pass.
```

## Description

```text
Emerald Summit is a free, student-run STEAM+ event at Emerald High School in Dublin, California, on Saturday, January 23, 2027. Use this app to plan your day and find your way around it.

EXPLORE SIX DISCIPLINES
Browse tracks in TechVerse, VentureVerse, BioSphere, NovaSphere, CivicVerse and ImagineX. See what each track is about, when it starts, which room it is in and how many seats are left.

PLAN YOUR DAY
Pick the tracks you want and see them in order on your schedule, as a participant or a spectator.

WORK WITH A TEAM
Share a project with your teammates and answer your track's questions before the Summit.

CHECK IN WITH ONE SCAN
Show the QR pass in your profile to a volunteer at the front desk.

GET SUMMIT ANNOUNCEMENTS
Organizers post schedule and room updates in the app. Turn on notifications to get them on your phone.

FOR EXPERTS AND VOLUNTEERS
Guest experts choose the tracks they will visit and share a short profile. Volunteers see their assignments, take attendance and log their hours.

Accounts are for people 13 and older. A parent or guardian can bring younger spectators with their own account.

Emerald Summit is presented by Emerald High School Academic Foundation (EAF), a 501(c)(3) nonprofit. The app is built by students and free to use.
```

## Keywords

```text
student,STEM,schedule,high school,Dublin,science,technology,business,law,arts,conference,expert
```

## What's new in 1.0.4

```text
The keynote reveal and EAF over the years are now in the app, in 3D. Open them from Summit '27 on Home. You can switch your role during sign-up, tracks at the same time sit side by side on the schedule, and times are always California time. If something doesn't load, the app tells you and lets you try again.
```

## What's new in 1.0.3 (released Dec 29, 2026)

```text
The keynote is at 9:30 AM, and it's now on everyone's day. You'll see it first on My Day and Home, and the countdown runs to it. The Calendar shows the right times for check-in, the keynote, lunch and closing.
```

## What's new in 1.0.2 (released Dec 28, 2026)

```text
Exhibiting with a team at TechVerse? You can now add another track at the same time. The app asks you to agree with your team first, and your teammates are notified when you'll be away. My Day shows who is away and when. You can also report a Summit Team card or a team project.
```

## What's new in 1.0.1 (released Dec 27, 2026)

```text
Signing in is simpler. Continue with Apple, Google or your email, all on one screen. New here? Archie asks for your role first, then helps you set up the rest. Experts can use their LinkedIn photo as their headshot.
```

## App Review information

**Sign-in required:** yes. Email and password: `env.review.json`, made by
`python3 tool/create_review_account.py`. Paste them into App Store Connect
only.

**Notes:**

```text
Emerald Summit is the companion app for a free, one-day student event at Emerald High School in Dublin, California, on January 23, 2027. It is published by the event's organizer, Emerald High School Academic Foundation, a 501(c)(3) nonprofit.

HOW TO SIGN IN
People normally sign in with Apple, Google or a code sent by email. For review, use the account in the Sign-In Information fields:
1. On the first screen, type the review email under "or" and tap "Continue with email".
2. A password box appears for this account. Type the password and tap "Continue".
You land on Home as a participant.

WHY AN ACCOUNT IS NEEDED
The app saves each person's schedule, holds their seat in a track, and makes their check-in pass. The event's public information is on our website without an account.

THINGS YOU MAY LOOK FOR
- Delete account: tap the picture at the top of Home to open Profile, then Delete account. Deleting the review account ends that sign-in. Please write to us if you need it again.
- Camera: used only by front-desk volunteers to scan check-in passes, so the review account does not show it.
- Photos: the app opens only the photos a person chooses.
- Donate: opens our nonprofit's donation page in the browser. Nothing is sold in the app and no feature depends on donating.
- What people write: organizers approve experts before their profiles are public. Team projects are seen only by the team and the organizers of that track. There is no chat or messaging between people. From version 1.0.2, Report on a Summit Team card or a team project sends us a report about the content or the person.
```

## Age rating

Answer the questions as they are worded that day. For this app:

- Violence, sexual content, language, drugs, gambling, contests, medical: none.
- Unrestricted web access: no. Links open one page in the browser.
- Messaging or chat between people: no.
- Content made by users: yes (expert profiles, team projects).
- Advertising: no.

Accounts are for people 13 and older, so if the result is below 13+, choose
the higher rating of 13+.

## App Privacy

**Do you collect data?** Yes. **Used to track people?** No, for every type.
**Linked to the person?** Yes, for every type below.

| Apple's type | What it is here | Purpose |
| --- | --- | --- |
| Name | Account name; an 8th grader's parent or guardian | App Functionality, Developer's Advertising or Marketing |
| Email Address | Account email; an 8th grader's parent or guardian | App Functionality, Developer's Advertising or Marketing |
| Phone Number | Mobile number; an 8th grader's parent or guardian | App Functionality, Developer's Advertising or Marketing |
| Other User Contact Info | An expert's LinkedIn link | App Functionality |
| Photos or Videos | Expert headshots, bug report screenshots | App Functionality |
| Customer Support | Bug reports, feedback, and reports about a profile, project or person | App Functionality |
| Other User Content | Track answers, team projects, expert bio | App Functionality |
| User ID | Account ID | App Functionality |
| Device ID | Notification address | App Functionality |
| Product Interaction | Activity record, tracks picked, check-in | App Functionality, Analytics |
| Other Diagnostic Data | Device, recent pages and errors in a bug report | App Functionality |
| Other Data Types | School, grade, job title, organization, agreements | App Functionality |

"Developer's Advertising or Marketing" is there because the policy says EAF
may contact students and experts about future programs. It does not mean ads.

**Not collected:** location, contacts, health, financial information, browsing
or search history, purchases. Donations happen on Zeffy's page, not in the app.

## Before submitting

1. The privacy policy address above opens without signing in.
2. The build used `env.release.json` (see [TESTFLIGHT.md](../TESTFLIGHT.md)).
3. Sign in with Apple works in the TestFlight build, and so does the review
   account.
4. The screenshots match the build. Upload all three sets in `apple/`: Apple
   requires the medium iPhone (1206x2622) and the 13-inch iPad (2064x2752).
