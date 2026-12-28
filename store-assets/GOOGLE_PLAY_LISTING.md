# Google Play listing and forms

Answers for Play Console, in the order to do them. The words match
[APP_STORE_LISTING.md](APP_STORE_LISTING.md) and the privacy policy
(`src/models/privacy.ts` in the website); keep all three in step. Google
sometimes rewords its questions: answer what the page asks that day.

## 1. Create app

| Field | Value |
| --- | --- |
| App name | Emerald Summit |
| Package name | `org.ehsacademics.summit` (permanent) |
| Default language | English (United States) |
| App or game | App |
| Free or paid | Free |

## 2. Store listing

**Short description** (80 characters or fewer)

```text
Pick your tracks, plan your day and check in at Emerald Summit in Dublin, CA.
```

**Full description:** the Description box in
[APP_STORE_LISTING.md](APP_STORE_LISTING.md), unchanged.

| Field | Value |
| --- | --- |
| App icon | `google-play/icon-512x512.png` |
| Feature graphic | `google-play/feature-graphic-1024x500.png` |
| Phone screenshots | the 4 in `google-play/phone-1080x1920/` |
| 7-inch and 10-inch tablet screenshots | the 4 in `google-play/tablet-1440x2560/`, in both |
| Category | Education. Not Social, which brings in extra child safety rules |
| Email | support@ehsacademics.org |
| Website | https://emeraldsummit.ehsacademics.org |
| Phone | leave empty |

**Countries:** United States only.

## 3. App content

| Page | Answer |
| --- | --- |
| Privacy policy | https://emerald-summit.vercel.app/privacy |
| Ads | No, the app has no ads |
| Advertising ID | No. The build doesn't ask for that permission |
| News app | No |
| Government app | No. EAF is a nonprofit, not a government agency |
| Financial features | None |
| Health | None |

### Sign-in details (app access)

Some of the app is restricted. Add one set of instructions:

- **Name:** Participant account
- **Email and password:** from `env.review.json`, made by
  `python3 tool/create_review_account.py`. Paste them into Play Console only.
  Running the script again changes the password, so Apple's copy would need it
  too.
- **Instructions:**

```text
On the first screen, type the email under "or" and tap "Continue with email". A password box appears for this account. Type the password and tap "Continue". You land on Home as a participant. Other people sign in with Google or a code sent by email.

To report someone: open a discipline, tap Team, then Report on a card. To delete the account: tap the picture at the top of Home, then Delete account.
```

### Target audience

- **Ages:** 13-15, 16-17, and 18 and over. Nothing younger.
- **Could the store listing appeal to children under 13?** No.

Accounts are for people 13 and older. The policy and the agreement popup say so.

### Content rating

- **Email:** support@ehsacademics.org
- **Category:** the one for all other apps. Not a game, not social.
- Violence, fear, sexual content, language, drugs, alcohol, tobacco, gambling,
  crude humor: no.
- **Can people see or share content other people made?** Yes: expert profiles
  with a photo, and a project name shared with teammates. There is no chat.
- If it then asks: people can report a team project, a teammate or a Summit
  Team profile in the app; organizers approve expert profiles before they are
  public. There is no way
  to block someone, because nobody can message anyone.
- Shares a person's location with others: no.
- Buying digital goods, cash rewards, crypto: no.
- Web browser or search engine: no.

Answering yes about other people's content adds "Users Interact" to the
listing. That is expected.

### Data safety

| Question | Answer |
| --- | --- |
| Does the app collect or share user data? | Yes |
| Is all of it encrypted in transit? | Yes |
| How do people make an account? | An email with a sign-in code, and Google or LinkedIn (OAuth) |
| Link to delete an account | https://emerald-summit.vercel.app/privacy#delete |
| Can people ask for some data to be deleted without deleting the account? | No |

**Shared:** no, for every type. Supabase, Resend and Google (Firebase) process
it for us as service providers, which Google doesn't count as sharing.
**Processed ephemerally:** no, for every type.

"Required" is Google's word for data that any role has to give, even if others
don't.

| Google's type | What it is here | Required or optional | Purposes |
| --- | --- | --- | --- |
| Name | Account name; an 8th grader's parent or guardian | Required | App functionality, Account management, Developer communications, Advertising or marketing |
| Email address | Account email; an 8th grader's parent or guardian | Required | App functionality, Account management, Developer communications, Advertising or marketing |
| User IDs | Account ID | Required | App functionality, Account management |
| Phone number | Mobile number; an 8th grader's parent or guardian | Required (volunteers, organizers) | App functionality, Advertising or marketing |
| Other info (under Personal info) | School, grade, job title, organization, LinkedIn link, agreements | Required | App functionality, Account management |
| Photos | Expert headshots, bug report screenshots | Required (experts) | App functionality |
| App interactions | Tracks picked, check-in, activity record | Required | App functionality, Analytics |
| Other user-generated content | Team projects, track answers, expert bio, bug reports, reports about a profile or person | Required | App functionality |
| Diagnostics | Device, recent pages and errors, only in a bug report someone sends | Optional | App functionality |
| Device or other IDs | Notification address (Firebase) | Required | App functionality, Developer communications |

"Advertising or marketing" is there because the policy says EAF may contact
students and experts about future programs. The app has no ads.

**Not collected:** location, payment information, health, messages, videos,
audio, calendar, contacts, search or browsing history, installed apps, crash
logs. Donations happen on Zeffy's page in the browser.

## 4. Release

1. The upload key is made (Dec 27, 2026; README, **Android**).
2. `tool/build_google_play.sh`. It makes
   `build/app/outputs/bundle/release/app-release.aab`, signed.
3. Play Console → **Testing → Internal testing → Create release**. Keep Google
   Play's app signing on, and upload the file.
4. Set up Google sign-in for the new name ([SUPABASE.md](../SUPABASE.md) §3h).
   It needs Google Play's own fingerprint, which exists only after step 3.
5. Install from the internal testing link on a real phone. Check Google
   sign-in, email sign-in, a notification with the app closed, the check-in
   pass, Report, and Delete account on a spare account.
6. Send it to production.

**Release notes**

```text
The first Android version of Emerald Summit. Pick your tracks, see your day, share a project with your team and show your check-in pass at the front desk.
```

After it is live, put its address in `PLAY_STORE_URL` in the website's
`src/lib/appStores.ts`.
