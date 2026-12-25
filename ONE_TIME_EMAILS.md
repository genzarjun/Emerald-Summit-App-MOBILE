# One-time emails

Emails that go to each person in a group once. For an email to **everyone**, an
admin can use Profile → **Send a notification** in the app instead (README,
**Send a notification**). **Status:** `pick-tracks` was
sent on Dec 22, 2026 to the 53 people on the approved list. Resend accepted all
53; bounces and spam reports show up in Resend → Emails.

| Campaign | Who | Status |
| --- | --- | --- |
| `pick-tracks` | An account but no tracks yet | Sent Dec 22, 2026 to 53 people |
| `app-launch` | Everyone who finished signing up | Parked until the app is on the App Store |

One Edge Function sends both:
[one-time-email](supabase/functions/one-time-email/index.ts). Who gets each
one, and the record of who has, is in
[one_time_emails.sql](supabase/one_time_emails.sql).

They use the Summit's standard email design (README, **Email design**), from
[_shared/email.ts](supabase/functions/_shared/email.ts).

Both come from `Emerald Summit '27 App <app@ehsacademics.org>`, and replies go
to `support@ehsacademics.org`. `{first name}` works like in a push: with
no name on file, the greeting is just "Hi,".

## pick-tracks

Edit the text in [pick_tracks.ts](supabase/functions/one-time-email/pick_tracks.ts);
this is a copy.

**The list (Dec 22, 2026): 53 people**, everyone the rules match: 42 who
finished signing up (33 participants, 7 spectators, 2 experts) and 11 who
didn't. The organizer chose to include organizers' own accounts and people with
two accounts. The addresses aren't kept in this repo. Each person is checked
again as their email goes out, so anyone who picks a track or unsubscribes
first is skipped.

The rules leave out anyone with a track, volunteers and admins, anyone
with Email updates off, test accounts, and addresses never confirmed with a sign-in (they may be typos).

### Finished signing up

**Subject:** Pick your tracks for Emerald Summit '27

```text
Hi {first name},

We are thrilled to have you at the Emerald Summit '27! It's on Saturday, January 23, 2027 at Emerald High School in Dublin.

You have an account on the Emerald Summit website, but you haven't picked any tracks yet. The tracks you pick become part of your schedule for the day.

There are more than 30 tracks across six disciplines. For each one you pick, choose to participate (take part in the activity) or spectate (watch, no project needed). You can mix tracks from any discipline. Each one has a limited number of seats.

[Pick your tracks]  https://emerald-summit.vercel.app/disciplines

Open a track and choose Add to my day.

Questions? Feel free to reach out at support@ehsacademics.org

The Emerald Summit '27 team

You're getting this email because your Emerald Summit '27 account has no tracks yet.
Unsubscribe
```

Spectators and experts get the same email with one sentence changed, in place
of "For each one you pick...":
- Spectators: "Pick the ones you'd like to watch."
- Experts: "Pick the ones you'd like to serve in as an expert."

### Never finished signing up

**Subject:** Finish signing up for Emerald Summit '27

```text
Hi {first name},

We are thrilled to have you at the Emerald Summit '27! It's on Saturday, January 23, 2027 at Emerald High School in Dublin.

You started an Emerald Summit '27 account, but you haven't finished signing up.

Sign in with this email address and answer the last few questions. Then you can pick your tracks, which become your schedule for the day. There are more than 30 tracks across six disciplines.

[Finish signing up]  https://emerald-summit.vercel.app/home

Questions? Feel free to reach out at support@ehsacademics.org

The Emerald Summit '27 team

You're getting this email because you started an Emerald Summit '27 account with this address.
Unsubscribe
```

## Unsubscribe

Every email ends with an **Unsubscribe** link, and Gmail and Apple Mail can
show their own Unsubscribe button from the same link. The link opens
`/unsubscribe` on the website, which asks once and needs no sign-in. It turns
off **Email updates** (`profiles.email_updates`, on by default), the same
switch as in Profile on the website and in the app (the app needs a new
build). Turning it back on there undoes it.

Off means no one-time emails and none from Send a notification. Summit announcements,
notices and the night-before schedule still arrive, and so do sign-in codes and bug-report copies.
Any optional email added later must check
`email_updates` and carry the link too: `unsubscribeLinks` in
[_shared/unsubscribe.ts](supabase/functions/_shared/unsubscribe.ts). The links
are signed with the `EMAIL_LINK_SECRET` secret; changing it breaks the links in
emails already sent.

## Steps

**1. Set up** (once; **done Dec 22, 2026**). The secrets are kept in this Mac's
keychain, so they never have to be typed or pasted.
```bash
supabase db query --linked -f supabase/one_time_emails.sql
```
```bash
security add-generic-password -a "$USER" -s emerald-email-link -w "$(openssl rand -hex 32)"
```
```bash
supabase secrets set --project-ref dgrskmykbkvphnaasfzl EMAIL_LINK_SECRET="$(security find-generic-password -s emerald-email-link -w)"
```
```bash
supabase functions deploy email-unsubscribe one-time-email --no-verify-jwt --use-api --project-ref dgrskmykbkvphnaasfzl
```
The website's unsubscribe page must be live before any email links to it. After
changing an email's text, run the deploy line again.

**2. Test to one person.** Sends one email to `to`; only `notification_log` records it. It uses
that account's name and role; add `"name":"Maya"`, `"role":"expert"` (or
`"parentSpectator"`), or `"onboarded":false` to see the other versions.
```bash
curl -sS https://dgrskmykbkvphnaasfzl.supabase.co/functions/v1/one-time-email -H "x-email-secret: $(security find-generic-password -s emerald-one-time-email -w)" -d '{"campaign":"pick-tracks","mode":"test","to":"you@example.com","name":"Maya","onboarded":true}'
```

**3. Look at the list.** Sends nothing. `"list":true` shows names and addresses.
```bash
curl -sS https://dgrskmykbkvphnaasfzl.supabase.co/functions/v1/one-time-email -H "x-email-secret: $(security find-generic-password -s emerald-one-time-email -w)" -d '{"campaign":"pick-tracks","list":true}'
```

**4. Send to the approved list.** `only` is the list of addresses, and the
number in `confirm` must match how many are on it. Nobody else is emailed.
Leave `only` out, with `"confirm":"send pick-tracks to everyone"`, to send to
everyone the rules match. Up to 80 a call; run it again until `remaining` is 0.
```bash
curl -sS https://dgrskmykbkvphnaasfzl.supabase.co/functions/v1/one-time-email -H "x-email-secret: $(security find-generic-password -s emerald-one-time-email -w)" -d '{"campaign":"pick-tracks","mode":"send","only":["a@example.com","b@example.com"],"confirm":"send pick-tracks to 2 people"}'
```

Each person is recorded before their email goes out, so running it again never
emails anyone twice.

### If a run stops

- `failed_will_retry`: Resend refused these. The next run tries them again.
- `unsure`: Resend didn't answer, so the email may have gone out. These are
  never retried on their own. Look the address up in Resend → Emails. If it
  isn't there, set its row's `status` to `failed` and run again.

## app-launch (parked)

Edit the text in [app_launch.ts](supabase/functions/one-time-email/app_launch.ts).

**Subject:** The Emerald Summit '27 app is out

```text
Hi {first name},

The Emerald Summit '27 app is now on the App Store and Google Play. Sign in with the same email you use on the website, and your profile and schedule are already there.

In the app you can:
- See your day: your sessions, their times and rooms, and a countdown to Saturday, January 23
- Browse every discipline and session, and sign up for more
- Read updates from the organizers, with a notification on your phone when something changes
- Show your check-in pass, the QR code the front desk scans when you arrive
- Ask Archie about the Summit, like where a session is or what to bring

iPhone: {app store link}
Android: {google play link}

See you at Emerald High on January 23.

The Emerald Summit '27 team

You're getting this one-time email because you have an account on the Emerald Summit website. Questions? Reply to this email.
Unsubscribe
```

Before sending it:
- Set the `APP_STORE_URL` and `PLAY_STORE_URL` secrets. The send refuses to
  start without both. If only the iPhone app is out, take Google Play out of
  app_launch.ts and out of the `blocked` check in index.ts.
- The notifications line needs push to be live, on iPhone and Android.
- The Archie line needs the Archie chat to be on (`kArchieChatEnabled` is off,
  so the tab says "Archie is coming").
