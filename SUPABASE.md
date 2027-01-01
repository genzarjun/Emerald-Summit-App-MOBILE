# Connecting the Supabase backend (connectivity test)

Goal: prove the app pulls live data from your Supabase project. We use the
`announcements` table as the test — the **News** tab reads it live and shows a
banner telling you whether the data is live or local sample data.

## What you do in Supabase

### 1. Create the table + sample data
1. Open your project at https://supabase.com/dashboard.
2. Left sidebar → **SQL Editor** → **New query**.
3. Open [`supabase/announcements_setup.sql`](supabase/announcements_setup.sql)
   from this repo, copy all of it, paste into the editor, and click **Run**.
   - This creates `announcements`, enables Row Level Security with a
     **public read** policy, and inserts three sample rows.
4. Confirm it worked: left sidebar → **Table Editor** → `announcements` should
   show three rows.

### 2. Copy your project credentials
1. Left sidebar → **Project Settings** (gear) → **API**.
2. Copy two values:
   - **Project URL** — looks like `https://abcdefgh.supabase.co`
   - **Project API keys → `anon` `public`** (may be labeled **Publishable
     key**) — a long token.
3. ⚠️ Do **not** copy the `service_role` / **secret** key. That one bypasses
   security and must never go in the app. I only need the anon/public one.

### 3. Give me the two values
Paste the **Project URL** and the **anon/public key** into
[`lib/supabase_config.dart`](lib/supabase_config.dart) (replace the two
`PASTE_...` placeholders), or just paste them to me in chat and I'll drop them
in. The anon key is designed to live in client apps, so this is safe.

## What happens next (my side)
Once the credentials are in, I'll rebuild and run the app. On the **News** tab
you'll see:
- a green **"Live from Supabase · N announcements"** banner, and
- the three rows served from your database (not the bundled sample data).

Edit or add a row in the Supabase Table Editor, tap **refresh** in the app, and
the change shows up — that's the end-to-end proof the backend is connected.

## How this maps to the real app
`announcements` matches the table in the spec (section 05). The same pattern
extends to the rest of the schema below.

---

# Full backend setup (catalog, schedule, roles, announcements)

This activates the role-driven backend the app code already targets. Do it in
your **dev** project first.

## 1. Run the SQL (in this order)
Dashboard → **SQL Editor** → New query → paste each file → **Run**. Order
matters (later files reference earlier tables/functions):

1. `supabase/profiles_setup.sql` — *(already run if auth works)*
2. `supabase/profiles_extend.sql`
3. `supabase/announcements_setup.sql` — *(already run for the News test)*
4. `supabase/disciplines_setup.sql`
5. `supabase/sessions_setup.sql`
6. `supabase/registrations_setup.sql` — creates the `sessions_with_counts`
   view + the `register_for_session` RPC
7. `supabase/role_allowlist_setup.sql` — allowlist + enforcement triggers +
   `is_admin()`/`can_manage_discipline()` + manager write policies
8. `supabase/announcements_write_setup.sql` — admin write policies + Realtime
9. `supabase/announcement_reads_setup.sql` — per-user read state (unread badge)
10. `supabase/announcement_reads_opened.sql` — adds `opened_at` (per-card dot)
11. `supabase/seed_catalog.sql` — six disciplines + sample sessions

**Volunteers upgrade** (renames `mentor`→`volunteer`, adds per-volunteer
permissions, rooms, session assignments, and attendance). Run these in order,
**after** the eleven above:

12. `supabase/rename_mentor_to_volunteer.sql` — migrates the role string
    `mentor`→`volunteer` in `role_allowlist` + `profiles` (run FIRST of the
    upgrade, before the new trigger).
13. `supabase/profiles_capabilities.sql` — adds `volunteer_subtype` +
    `can_edit_sessions` / `can_post_announcements` / `can_check_in_front_desk`.
14. `supabase/role_allowlist_v2.sql` — adds the sheet's new columns, rewrites the
    enforcement trigger to set subtype + capabilities (with subtype defaults),
    updates `can_manage_discipline()`, adds `can_post_to_discipline()` /
    `can_check_in_front_desk()`, and lets scoped volunteers post announcements.
15. `supabase/rooms_setup.sql` — the admin rooms catalog + `sessions.room_id`;
    **auto-seeds rooms from the existing sessions' room strings and backfills
    room_id** (so current sessions keep their room with no admin work).
16. `supabase/session_volunteers_setup.sql` — volunteer↔session assignments +
    the admin-only, overlap-guarded `assign_volunteer_to_session` RPC + the
    admin `fetch_volunteers` / `fetch_session_volunteers` RPCs.
17. `supabase/attendance_setup.sql` — session-roster attendance
    (`fetch_session_roster` / `mark_session_attendance`, gated by assignment) and
    front-desk check-in (`fetch_attendee_directory` / `mark_summit_checkin`,
    gated by the front-desk capability).
18. `supabase/rooms_editor_insert.sql` — lets admins **and** session-editing
    ambassadors INSERT rooms (so a missing room can be added inline from the
    session editor); UPDATE/DELETE stay admin-only.
19. `supabase/assignment_notifications.sql` — adds `announcements.target_user_id`
    (personal announcements, RLS-scoped to the recipient) and upgrades
    `assign_volunteer_to_session` to (a) drop a personal "you're managing X"
    notification into the volunteer's feed on assignment and (b) return
    `registered_confirm` when the volunteer is already registered for that
    session, so the admin can confirm before assigning.
20. `supabase/unassign_notification.sql` — adds `announcements.session_id`, tags
    the "you're managing X" notice with it, and adds the
    `unassign_volunteer_from_session` RPC: removing a volunteer deletes the
    assignment, deletes that stale "managing" notice from their feed, and posts a
    "you're no longer managing X" notice (feed item + in-app banner).
21. `supabase/session_pages_setup.sql` — the vibrant session page: adds
    `sessions.hero_image_url` + `sessions.page_blocks` (both flow through
    `sessions_with_counts` automatically) and the public `session_photos` Storage
    bucket (one folder per session id) whose writes are gated to admins and the
    session's discipline editors. **Run this to activate hero photos, galleries,
    and content blocks — without it the session editor's photo/section edits fail.**
22. `supabase/announcement_dismissals_setup.sql` — the `announcement_dismissals`
    table backing the Summit announcements feed's swipe-left **"delete from my view"** (a
    per-user hide, RLS-scoped to the owner, that leaves the announcement in place
    for everyone else). Admins additionally get **"delete for everyone"**, which
    hard-deletes the row via the DELETE policy already in
    `announcements_write_setup.sql` (step 8) and propagates live over Realtime —
    no extra migration needed for that path. Without this migration the app
    degrades gracefully: swipe-to-hide just won't persist across restarts.
23. `supabase/rename_parent_to_parent_spectator.sql` — one-line data migration
    renaming the stored role string `parent` → `parentSpectator` (the app's
    SummitRole member was renamed for clarity; it's the role that auto-spectates).
24. `supabase/session_participation_setup.sql` — the **participation model**:
    adds `registrations.participation_type` (`participant`/`spectator`/`expert`)
    + `registrations.answers`, and `sessions.participant_questions` (both flow
    through `sessions_with_counts`). Redefines `register_for_session` (records the
    type + answers; capacity still counts every registration) and
    `fetch_session_roster` (now returns the type + answers for the Participants
    tab), and adds `set_session_manage` (admin self-manage a session),
    `session_time_conflicts` + `notify_session_time_conflicts` (warn the editor
    and notify affected people when a session's time change creates a clash), and
    **rebuilds the `sessions_with_counts` view** so the session-page columns
    (`hero_image_url`, `page_blocks`, `participant_questions`) are actually
    exposed — a `select s.*` view does NOT pick up columns added later, so without
    this rebuild the hero, content sections, and questions all read back null.
    **Run this to activate Participate/Spectate/Manage, per-session questions, the
    session-page fields, and edit-time conflict alerts — without it "Add to my
    day" still works but everyone registers as a plain participant, the
    Participants tab won't show project answers, and hero/sections/questions won't
    save.** Supersedes the `register_for_session` + view in step 6 and the
    `fetch_session_roster` in step 17.
25. `supabase/archie_setup.sql` — *(optional)* the **Archie daily question
    cap**: `archie_usage` (per user per Pacific-time day, owner-read RLS) + the
    `archie_bump_usage(limit)` SECURITY DEFINER RPC the `archie-chat` function
    calls before answering. Without it Archie is uncapped; with it, a failed
    check refuses the question instead of letting it through. See §3c.
26. `supabase/archie_history_setup.sql` — **Archie saved chats**:
    `archie_chats` + `archie_messages` (owner-only RLS; users read, add to, and
    delete only their own chats). Limits live in triggers: **10 chats per user**
    (creating an 11th deletes the least-recently-used) and **15 questions per
    chat** (`archie_chat_full` error). Adds the admin-only
    `archie_recent_exchanges()` RPC — recent question/answer pairs with **no
    user identity** — behind Profile → *Archie insights*. The app saves via
    the `archie_save_exchange()` RPC, which writes the chat and both messages
    in **one transaction** (an earlier version used a client-side bulk insert
    that failed silently and left empty chats; re-running this file installs
    the RPC and deletes those empty chats). Safe to re-run. Without it, Archie
    still chats but nothing is saved and the history sheet can't load.
27. `supabase/registration_answers_edit.sql` — adds the
    `update_registration_answers(session_id, answers)` SECURITY DEFINER RPC so a
    participant can **edit the answers they gave when registering** ("Edit my
    answers" on the session page). It only updates the caller's own
    registration's `answers`. Without it, saving edited answers fails with an
    error snackbar (registering still works).
28. `supabase/teams_setup.sql` — **solo/team projects**: the `teams` table
    (RPC-only, no client grants), `registrations.project_mode` /
    `project_name` / `team_id`, team-code helpers (`team_code_prefix` — TV, VV,
    BS, NS, CV, IX — and `new_team_code`), an empty-team cleanup trigger, and
    the RPCs `find_team`, `update_my_registration`, `fetch_my_project`.
    **Redefines `register_for_session`** (drops the older overloads; adds the
    project params) and **`fetch_session_roster`** (adds project/team columns
    and lets the session's discipline editors read it). **Required by the
    current app: until it's run, participating fails** (the app sends the new
    project parameters). Safe to re-run.
29. `supabase/teams_ownership_setup.sql` — **team owners + size limits**:
    `teams.owner_id` (backfilled from the creator), `sessions.max_team_size`
    (default 4; **rebuilds `sessions_with_counts`** so it's exposed), an
    internal `team_hand_off` helper, the `transfer_team_ownership` RPC, and new
    versions of `find_team`, `register_for_session`, `update_my_registration`
    (both gain `p_new_owner_id`; the old signatures are dropped),
    `fetch_my_project` (owner + member details), `fetch_session_roster` (adds
    `is_team_owner`), and the empty-team trigger. **Run before shipping the
    current app: until then, saving a session in the editor fails (it writes
    `max_team_size`), and owner hand-off, team-full checks, and the roster's
    owner marker don't work.** Safe to re-run.
30. `supabase/team_size_limits.sql` — narrows `sessions.max_team_size` to
    **1–8** (1 = **solo only**, no teams; anything above 8 is clamped to 8) and
    redefines `find_team`, `register_for_session`, and `update_my_registration`
    (same signatures) to refuse creating or joining a team in a solo-only
    session (`teams_not_allowed`). People already on a team keep it. **Run
    before shipping the current app** — without it, saving "No teams allowed"
    in the editor fails the old 2–50 check. Safe to re-run.
31. `supabase/project_prompt_setup.sql` — adds `sessions.project_prompt`
    (nullable; null = the default "What is your project name?") so editors can
    **reword the built-in project question** per session, and **rebuilds
    `sessions_with_counts`** to expose it. **Run before shipping the current
    app** — without it, saving a session in the editor fails (it writes
    `project_prompt`). Safe to re-run.
32. `supabase/team_members_setup.sql` — **teammate notices + removing
    members**: a trigger on `registrations` posts a personal *"X joined your
    team"* announcement to every other member when someone joins a team; the
    owner-only `remove_team_member` RPC takes someone off a team (they stay
    registered, with no project answer) and notifies them; `teams.removed_user_ids`
    + a `before` trigger stop removed people rejoining; `find_team` reports
    `removed`. Team notices leave `announcements.session_id` null so
    volunteer-unassign cleanup never deletes them. Safe to re-run.
33. `supabase/team_leave_notices.sql` — more team notices, all via triggers
    (no app change): *"X left your team"* to remaining members when someone
    leaves (solo, switching teams, or unregistering); *"X was removed from your
    team"* to the other members when the owner removes someone; and *"You're
    now the owner"* to whoever takes over a team. Silent while a session is
    being deleted or when the last member leaves. Notices set `created_by`
    to the acting user, or null once that account is gone (step 103), so account
    deletions are never blocked. Safe to re-run.
34. `supabase/session_delete_admin_only.sql` — splits the sessions write
    policy so **only admins can delete sessions**; session-editing volunteers
    keep insert + update. Safe to re-run.
35. `supabase/session_cancel_notices.sql` — a `before delete` trigger on
    `sessions` that sends everyone who had the session on their schedule
    (registrants + its assigned volunteers, minus whoever deleted it) a personal
    *"Session cancelled"* announcement with its title and time. Also fires for
    sessions removed by deleting their discipline. Safe to re-run.
36. `supabase/discipline_delete_dashboard_only.sql` — **disciplines can only be
    deleted from the Supabase dashboard**: replaces the admin `for all` policy
    with insert + update policies and revokes DELETE from app roles, so no app
    user (admins included) can delete one. A dashboard delete (Table Editor or
    `delete from public.disciplines where id = '…'`) still cascades to its
    sessions and sends each session's "Session cancelled" notices — use DELETE,
    not TRUNCATE, which skips triggers. Safe to re-run.

37. `supabase/archie_knowledge_setup.sql` — creates the **private** Storage
    bucket `archie` that holds Archie's knowledge base (`knowledge.md`, see
    §3c). No policies: the function reads it with the service role and admins
    upload it from the dashboard. Without it (or without the file) Archie works,
    just without the fact sheet.

38. `supabase/roster_profile_details.sql` — `fetch_session_roster` also returns
    each registrant's `role` and `details` (school, grade, phone, expertise,
    bio), so session organizers can tap a person on the Participants / Experts
    tabs to see their profile. Same gate as before (assigned volunteer, admin,
    or editor of the session's discipline); `profiles` RLS stays own-row only.
    Until it's run, the sheet says profile details aren't available yet.
    Safe to re-run.

39. `supabase/participant_deadline.sql` — adds `sessions.participant_deadline`
    (timestamptz, null = no deadline), **rebuilds `sessions_with_counts`** to
    expose it, and redefines `register_for_session` (same signature) to refuse
    new **participants** after the deadline (`participation_closed`).
    Spectators and experts still register while seats are left; existing
    participants keep their spot. **Run before shipping the current app** —
    without it, saving a session in the editor fails (it writes
    `participant_deadline`). Safe to re-run.

40. `supabase/volunteer_hub.sql` — adds the `fetch_volunteer_hub()` RPC behind
    the in-app **Volunteer hub**: volunteers and admins get every other
    onboarded volunteer's and admin's name, role, subtype and mobile number
    (from `details->>'phone'`). Anyone else gets an error. `profiles` RLS
    stays own-row only. Drops and recreates the function, so re-run it if you
    ran the first version (that one failed on every call). Safe to re-run.

41. `supabase/session_organizer_notices.sql` — **session co-workers + organizer
    notices**: opens `fetch_session_volunteers` to the session's organizers
    (its `session_volunteers`) and discipline editors, and adds role + phone
    (email stays admin-only), for the session page's **Volunteers** tab. Adds
    two triggers that post personal notices to a session's organizers: *"New
    expert"* when someone registers as an expert, and *"X is now helping you
    manage …"* when another organizer is added (admin assign or self-manage).
    Drops and recreates `fetch_session_volunteers`. Safe to re-run.

42. `supabase/qr_checkin_setup.sql` — **QR front-desk check-in**. Adds
    `scan_summit_checkin(p_attendee_id)` (front-desk volunteers / admins only):
    checks the scanned attendee in atomically and reports *not found* /
    *already checked in* (keeping the original arrival time) / *checked in*. Undo
    reuses `mark_summit_checkin(id, false)`. Also adds `my_summit_checkin()`,
    which returns only the caller's own `present` + `checked_in_at` for the
    status line on their Profile QR pass. Also redefines
    `fetch_attendee_directory` to list **only onboarded accounts**. A blank
    `profiles` row is created as soon as someone *requests* a sign-in code, so
    without this, never-verified or typo'd emails show up at the front desk.
    Scans of such an id report *not found*. Adds `fetch_checkin_stats()` (onboarded
    accounts per role + how many are checked in) for the front desk's live
    stats. Turns on **Realtime for `summit_checkins`**: it adds the table to
    `supabase_realtime` and gives front-desk volunteers/admins a read policy,
    which Realtime needs before it delivers changes. Every desk's stats and
    list then update when any desk checks someone in. Writes stay RPC-only.
    Needs `attendance_setup.sql` first. Safe to re-run.
43. `supabase/announcement_attachments.sql` — **photos & files on
    announcements**. Adds `announcements.attachments` (jsonb list of
    `{url, path, name, type, size}`), the public `announcement_attachments`
    Storage bucket (10 MB per file), and `can_post_announcements()`. Uploads must
    go in the uploader's own `<user_id>/` folder and are limited to admins and
    volunteers with `can_post_announcements`. No list policy, so the bucket
    can't be enumerated. Owners and admins can delete (cleanup after a failed
    post, or a delete-for-everyone). Without it, plain posts still work and
    only posting with attachments fails. Safe to re-run. *(Run on the dev
    project.)*

44. `supabase/volunteer_hours_setup.sql`: **volunteer hour logs** behind
    Profile → *Track volunteer hours*. Adds the `volunteer_hour_logs` table
    (start, end, description; end after start, 24 hours max, 1–500 character
    description), `is_volunteer_or_admin()`, and owner-only RLS where only
    volunteers and admins can add or edit. Summit-day hours aren't stored; the
    app counts them from `session_volunteers`. Without it the hours screen
    shows a load error. Safe to re-run.

45. `supabase/summit_followup_setup.sql`: the **summit date** and the
    post-summit follow-ups. `summit_settings` (one row; `summit_date` is
    `2027-01-23` on dev since Nov 14, 2026; set with
    `update public.summit_settings set summit_date = 'YYYY-MM-DD';`),
    `summit_feedback_open()` (true once the last session of summit day has
    ended, Pacific) and `fetch_summit_status()`; `expert_feedback` (1 to 5
    rating + optional comment for the app, the summit, and each session the
    expert served in) behind `submit_expert_feedback`; `eaf_future_interest`
    (volunteers/admins: volunteer for EAF again? yes/no) behind
    `set_eaf_future_interest`. Both RPCs check the role and that feedback is
    open. Safe to re-run. *(Run on the dev project.)*
46. `supabase/hours_sheet_sync.sql`: keeps the **volunteer hours Google Sheet**
    in sync. A `private` schema (no API access) holds `hours_sheet_sync`
    (function URL, shared secret, dirty flag); triggers on hour logs, session
    assignments, session times, volunteer/admin profiles, feedback and the
    summit date mark it dirty; the `sync-hours-sheet` pg_cron job (every
    minute) calls the function while dirty, and hourly regardless. After
    running it, once:
    - deploy `supabase functions deploy sync-hours-sheet --no-verify-jwt`;
    - pick a random secret, set it as the function secret `HOURS_SYNC_SECRET`
      and insert it with the function URL into `private.hours_sheet_sync`
      (the SQL is in the file's header comment). Keep it out of git;
    - create the spreadsheet, share it with `GOOGLE_SERVICE_ACCOUNT_EMAIL` as
      **Editor** (ownership isn't needed), and set `HOURS_SHEET_ID` (optional
      `HOURS_SHEET_TAB`, default first tab). The function writes the header
      row itself, so an empty sheet is fine.
    Until `HOURS_SHEET_ID` is set the function returns "skipped". The file
    also grants `service_role` SELECT on the eight tables the function
    reads (this project doesn't grant it table access by default; without
    it the function fails with "permission denied for table profiles").
    *(Run, deployed and connected on the dev project; `HOURS_SHEET_TAB` is
    set to `Volunteer Hours`, so renaming that tab needs the secret updated.)*

47. `supabase/expert_approval.sql`: **expert accounts need an admin's
    approval.** Adds `profiles.expert_status` (`pending` / `approved` /
    `declined`) and `expert_requested_at`; rewrites `enforce_role_allowlist`
    so picking Expert makes an account pending and nothing but
    `review_expert()` can approve it; makes every existing expert pending
    (no per-sign-up notice to admins; re-running also removes the one an
    earlier version of the file added); adds
    `fetch_expert_requests()` / `review_expert()` (admin only),
    `acknowledge_expert_decline()`, and `session_experts()` (approved experts
    registered for a session, for the session page). Redefines
    `register_for_session` (same signature as participant_deadline.sql) to
    refuse expert sign-ups from anyone who isn't an approved expert. Run
    before shipping the current app, or expert accounts can't get past the
    waiting screen. Safe to re-run. *(Run on the dev project 2026-10-19.)*

48. `supabase/role_change_downgrades.sql`: **role changes move sessions down
    to spectating**, and the admins' **"Experts waiting for approval"**
    notice. A `profiles` trigger on role changes (`apply_role_change`)
    turns participating / expert / managing rows the new role can't keep
    into spectating (leaving the team: handed to the teammate who joined
    first, or deleted if no one else is on it; a full managed session is
    dropped instead). Adds `preview_role_change(role)` for the Change role
    screen, one rolling notice per admin with the waiting count
    (`refresh_expert_queue_notice`), and `profiles.expert_queue_seen_at` for
    the Home badge. Redefines `review_expert` so declining leaves expert
    sign-ups to the role trigger. Also posts every other admin a *"A session
    lost a manager"* notice when a role change ends someone's managing.
    Safe to re-run. *(Run on the dev project
    2026-10-19.)*

49. `supabase/summit_metrics.sql`: **admin metrics.** Adds
    `fetch_summit_metrics()` (admin only) for Profile → Metrics: every
    onboarded account's role, school and grade (no names, emails or phones)
    plus every registration with its discipline, as one jsonb. The session
    Metrics tab needs nothing new (it reads `fetch_session_roster`). Safe to
    re-run. *(Run on the dev project 2026-10-20.)*

50. `supabase/role_allowlist_email_fix.sql`: **the allowlist matches the
    sign-in email.** `enforce_role_allowlist` reads the email from
    `auth.users` and copies it onto `profiles.email`. Before this, a user could
    write an admin's address into their own profile row and keep the admin
    role. Safe to re-run. *(Run on the dev project 2026-10-25.)*

51. `supabase/registrations_lockdown.sql`: **registrations only through the
    RPC.** Drops the direct INSERT policy and grant on `registrations`.
    `register_for_session` locks the session row while it counts seats and
    takes `p_intent` (`add` / `remove`; null toggles, for older builds).
    Safe to re-run. *(Run on the dev project 2026-10-25.)*

52. `supabase/session_times_two_digit.sql`: **two-digit hours.** Pads
    `start_time` / `end_time` values like `9:30` to `09:30`, since these are
    text and the database sorts them as text. The editor already saves two
    digits. Safe to re-run. *(Run on the dev project 2026-10-27.)*

53. `supabase/allowlist_sync_secret.sql`: **sync-allowlist needs a shared
    secret.** Adds `private.allowlist_sync` (function URL + a secret
    generated in the database) and `private.flush_allowlist_sync()`, and
    points the `pull-from-sheets` cron job at it, so every call sends
    `x-sync-secret`. After running it, once: copy
    `select secret from private.allowlist_sync;` into
    `supabase secrets set ALLOWLIST_SYNC_SECRET=...`, then redeploy
    `supabase functions deploy sync-allowlist --no-verify-jwt`. In that
    order: the new function refuses calls until the secret is set. Safe to
    re-run (keeps the secret). *(Run on the dev project 2026-10-27.)*

54. `supabase/announcements_insert_lockdown.sql`: **announcements are
    posted as yourself.** The insert policy requires
    `created_by = auth.uid()`, and only admins may set `target_user_id`
    (personal notices) or `session_id`. A trigger fills `author` from the
    poster's profile name on inserts from the app, so it can't be typed in.
    Notices posted by SECURITY DEFINER RPCs and triggers are unaffected.
    Safe to re-run. *(Run on the dev project 2026-10-27.)*

55. `supabase/team_codes_v2.sql`: **harder team codes.** New codes are the
    prefix plus 6 characters from `gen_random_bytes` (no 0, O, 1, I or L),
    e.g. `TV7KQ4MX`; existing codes keep working. `find_team` answers
    `too_many_tries` after 10 codes that match no team in 15 minutes, and
    becomes VOLATILE (it records misses in `private.team_code_misses`).
    Safe to re-run. *(Run on the dev project 2026-10-27.)*

56. `supabase/storage_upload_limits.sql`: **upload limits on the public
    buckets.** `session_photos` and `gallery_photos` take photos only (10
    MB); `announcement_attachments` keeps 10 MB and takes only the types the
    compose screen labels, plus `application/octet-stream`. HTML, SVG and
    script uploads are refused. Safe to re-run. *(Run on the dev project 2026-10-27.)*

57. `supabase/registrations_manage_overlap.sql`: **managing and signing
    up never overlap.** `register_for_session` (same signature as step 51)
    refuses any sign-up, expert included, for a session the caller manages
    or one that overlaps it. `assign_volunteer_to_session` and
    `set_session_manage` refuse a session the person is signed up for (they
    remove it from their day first), replacing the admin's "Assign anyway?"
    step. All return `conflict` with a `conflict_kind`. Safe to re-run.
    *(Run on the dev project 2026-10-27.)*

58. `supabase/allowlist_sheet_notice_grants.sql`: **lets `sync-allowlist`
    post its admin notice.** Grants `service_role` select, insert, update and
    delete on `announcements` (and select on `profiles`) for the "Problem with
    the Google Sheet" notice (§3). Without it every sync logs a
    `permission denied for table announcements` warning and no notice goes
    out, though the allowlist itself still syncs. Safe to re-run.
    *(Run on the dev project 2026-10-27.)*
59. `supabase/notifications_setup.sql`: **the bell's Notifications list**,
    separate from News. Adds `notifications` (owner-only reads; rows written
    only by the triggers and functions in the file), copies every personal
    notice (`target_user_id`) there and every new post to the people it
    reaches, adds `mark_notifications_read` and session reminders
    (`queue_my_session_reminders`, which the app and website call every 5
    minutes; reminders start once `summit_date` is set), and adds the table to
    Realtime. Until it's run both clients keep personal notices in News. Safe
    to re-run. *(Not run yet.)*
60. `supabase/dev_login_lockout.sql`: **lockout for test sign-in** (§3b).
    Adds `dev_login_failures`, which the `dev-login` function uses to refuse
    with `429` after 5 wrong passwords from one address in 15 minutes, or 50
    from anywhere in an hour. Run it, then redeploy `dev-login`. Safe to
    re-run. *(Not run yet.)*

61. `supabase/eighth_grade_participation.sql`: **8th graders participate
    only where allowed.** Adds `sessions.allow_eighth_graders` (default
    false), rebuilds `sessions_with_counts` with it, adds `grade_number`, and
    makes `register_for_session` refuse a new participant in 8th grade on a
    session without the box (`eighth_grade_not_allowed`) or in 7th grade and
    below (`middle_school_not_allowed`). Spectating stays open to everyone.
    Run after `registration_closed_lock.sql`; it carries that check over.
    Safe to re-run. *(Run on the dev project 2026-11-13.)*

62. `supabase/volunteer_conflict_override.sql`: **managing replaces a
    clash.** A person does one thing at a time. Adds two admin-only RPCs:
    `preview_manager_assignment(p_session_id, p_user_id)`, which lists what
    assigning them would take off their day (their sign-up for this session,
    overlapping sign-ups, overlapping managed sessions, with team details),
    and `assign_manager_replacing_conflicts(p_session_id, p_user_id)`, which
    removes all of that and assigns them in one transaction, with one notice
    to the person. The registration triggers handle teams. Old "You're
    managing" notices for replaced sessions stay as dated records.
    `assign_volunteer_to_session` and `set_session_manage` are unchanged.
    Run after `registrations_manage_overlap.sql`, `teams_ownership_setup.sql`,
    `team_leave_notices.sql` and `unassign_notification.sql`. Safe to
    re-run. *(Run on the dev project 2026-11-13.)*

63. `supabase/bug_reports_setup.sql`: **bug reports and feedback.** Adds the
    `bug_reports` table (read your own; admins read all; no direct writes),
    the private `bug_report_screenshots` bucket (10 MB images, each person
    uploads into their own `<user_id>/` folder), `submit_bug_report(...)`,
    which saves a report with a server-built snapshot of the sender's
    account (profile minus phone, school, grade and emergency
    contact, sessions, teams, managed
    sessions, removals, check-in, allowlist rows, last 10 notifications and
    hour logs, summit_settings) and allows 10 an hour, and the admin-only
    `set_bug_report_status(p_id, p_status)`. Then deploy the
    `bug-report-email` function (§3d) for the emailed copies; reports save
    without it. Run after the files it names at the top. Safe to re-run.
    *(Run on the dev project 2026-11-14; a test report saved as Bug #1.)*
64. `supabase/activity_log_setup.sql`: **activity log.** Adds the
    `activity_log` table (admins read; nobody writes directly) and triggers on
    `profiles`, `registrations`, `summit_checkins` and `session_volunteers`
    that record sign-ups, schedule picks and drops, participation and team
    changes, check-ins and volunteer assignments, plus the admin-only
    `activity_feed` view with names joined in. A person's rows are deleted
    with their account. Run after the files it names at the top. Safe to
    re-run. *(Run on the dev project 2026-11-14.)*

65. `supabase/announcement_edits.sql`: **posters edit their own
    announcements.** Adds `announcements.edited_at` (set by a trigger when
    an edit from the API changes the title, body or attachments; pinning
    doesn't count and clients can't set it), an UPDATE policy for the post's
    author while `can_post_to_discipline` still allows them, and a guard
    trigger so a non-admin's update can only change title, body and
    attachments. `notify_from_announcement_update` also copies an edited
    title into the bell's "X posted to Y" note without marking it unread.
    Run after `announcements_insert_lockdown.sql` and
    `notifications_setup.sql`. Additive; safe to re-run. *(Run on the dev project
    2026-11-20.)*

66. `supabase/expert_beamentor.sql`: **expert BeAMentor clearance.** Adds
    `profiles.beamentor_submitted_at`, `beamentor_verified_at` and
    `beamentor_verified_by` (a guard trigger lets only the RPCs set them),
    `mark_beamentor_submitted()` (the expert ticks the box; also sets
    `expert_status = 'approved'` for full access), a new `review_expert`
    that verifies and posts "Your BeAMentor clearance is verified",
    `fetch_expert_dashboard()` for the admins' Not verified / Verified
    tabs (only experts who ticked BeAMentor), the admins' "Experts waiting for verification" notice,
    and the public `expert_photos` bucket (each person writes their own
    folder). Run after `role_change_downgrades.sql` and `code_of_conduct.sql`.
    Safe to re-run. *(Run Nov 21, 2026.)*
67. `supabase/announcement_activity_log.sql`: **log announcements.** A
    trigger on `announcements` writes `announcement_posted`,
    `announcement_edited` and `announcement_deleted` rows to `activity_log`
    for posts to everyone or a discipline (personal notices are skipped),
    with who did it, a full copy of the post, and how it came in
    (`details.via`: website or app, dashboard / SQL, server key). The
    "who deleted it" query is at the top of the file. Run after
    `activity_log_setup.sql`. Safe to re-run. *(Run Nov 21, 2026; tested in
    a rolled-back transaction: post, edit and delete as an admin, and
    post and delete from SQL, each logged correctly.)*
68. `supabase/activity_log_more.sql`: **log tracks, switches, permissions,
    disciplines, hours and the allowlist.** Triggers write
    `track_created/edited/deleted`, `summit_setting_changed`,
    `permissions_changed`, `expert_verified`,
    `discipline_created/edited/deleted`, `hours_logged/edited/deleted` and
    `allowlist_added/changed/removed` to `activity_log`, with old and new
    values and `details.via`. Unchanged rewrites (the 5-minute sheet sync)
    log nothing. Run after `announcement_activity_log.sql`. Safe to re-run.
    *(Run Nov 21, 2026; each tested in a rolled-back transaction, including
    a permission change coming from the sheet and an expert verified
    through `review_expert`.)*

69. `supabase/participant_question_switches.sql`: **switch a track's
    questions off.** Adds `sessions.ask_participant_questions` and
    `sessions.ask_project_name` (both default true, so existing tracks are
    unchanged) and rebuilds `sessions_with_counts` with them. With questions
    off, `register_for_session` ignores any project choice and answers and
    saves a plain participant registration. With the project name off, solo
    saves no name and a new team is named after its creator through
    `default_team_name` ("Alex's team", or "Team TV1234");
    `update_my_registration` follows the same rule. Until it's run, the
    website's two switches stay greyed out. Run after
    `eighth_grade_participation.sql` and `team_size_limits.sql`. Safe to
    re-run. *(Run Nov 22, 2026.)*
70. `supabase/activity_log_question_switches.sql`: **log the question
    switches.** Redefines `activity_from_sessions` and
    `activity_track_snapshot` so `track_edited` records
    `ask_participant_questions` and `ask_project_name` when either flips,
    and `track_created` / `track_deleted` keep both in their copy of the
    track. Run after `activity_log_more.sql` and
    `participant_question_switches.sql`. `activity_log_more.sql` lists the
    two switches for `track_edited` too, so re-running it keeps logging
    flips; run this file again after it so created and deleted tracks keep
    the switches in their copy. Safe to re-run. *(Run Nov 22, 2026.)*
71. `supabase/allowlist_skip_unchanged.sql`: **the 5-minute sheet sync
    stops rewriting unchanged rows.** A `BEFORE UPDATE` trigger on
    `role_allowlist` drops an update when only `updated_at` differs, so the
    sync no longer touches every volunteer's and admin's profile (and runs
    all the profile triggers) every 5 minutes. Real changes from the sheet,
    new rows and removals work as before. `updated_at` now means the last
    real change, not the last sync. Run after `role_allowlist_v2.sql` and
    `activity_log_more.sql`. Safe to re-run. *(Run Nov 22, 2026; tested
    in a rolled-back transaction: a same-values upsert changed nothing and
    logged nothing, and a permission change still updated the profile and
    logged `allowlist_changed` and `permissions_changed`.)*
72. `supabase/rls_once_per_query.sql`: **access rules check who you are
    once per query.** Rewrites 39 policies so `auth.uid()`, `auth.email()`,
    `is_admin()`, `is_volunteer_or_admin()` and `can_create_rooms()` are
    wrapped in `(select ...)`, which Postgres runs once per query instead of
    once per row. Who can see or change what is unchanged. Run it last: if an
    older file that creates one of these policies is re-run, run this again
    afterwards, and write new policies in the `(select ...)` form. Safe to
    re-run. *(Run Nov 22, 2026, together with a re-run of
    `qr_checkin_setup.sql`; tested first in a rolled-back transaction: an
    admin, a front-desk volunteer, a participant and an expert each saw the
    same rows in all 25 tables before and after, except that admins and
    front-desk volunteers could now read `summit_checkins`, as intended.
    Supabase's performance advisor went from 29 per-row warnings to 0.)*

73. `supabase/participation_cap.sql`: **participate in up to 3 tracks;
    time conflicts on a switch.** Adds `summit_settings.max_participating`
    (default 3, null = no cap) and `summit_settings.schedule_conflicts_on`
    (default false). `register_for_session` raises
    `participation_limit_reached` (hint: the message) past the cap for
    participants only, and skips its overlap checks while the switch is off
    (a manager still can't sign up for their own track). Run after
    `participant_question_switches.sql`. Safe to re-run. *(Run Nov 22, 2026;
    tested first in a rolled-back transaction: a 4th participate was refused,
    overlapping spectating went through, and with the switch on an
    overlapping add was refused.)*
74. `supabase/schedule_conflict_resolver.sql`: **defines
    `resolve_schedule_conflicts(p_apply)`** for when times are final (see
    the README's **Participation cap and the time-conflict switch**). Only
    defines it; preview with `select * from resolve_schedule_conflicts();`,
    apply with `(true)` after turning `schedule_conflicts_on` on. Not
    callable from the apps. Run after `participation_cap.sql`. Safe to
    re-run. *(Defined Nov 22, 2026; tested in a rolled-back transaction: the
    preview matched what it removed, one notice per removed track, and a
    second run found nothing. Re-run Dec 10, 2026: the notice now ends "from
    the Explore tab". Called Dec 10, 2026 after the times were final: 6
    registrations removed from 4 people, and a second preview found none.)*
75. `supabase/expert_public_profiles.sql`: **expert cards on a track
    page.** `session_expert_profiles(p_session_id)` returns each approved
    expert signed up for the track with their photo, name, title, company,
    area of expertise and bio, plus their LinkedIn address only when they
    chose to show it to students (`details.linkedin_visible = 'yes'`).
    `session_experts` (names only) stays for the app. Later the same day it
    gained `public_experts()`, the **Experts** page: every approved expert
    serving in at least one track, with the same fields and their tracks.
    Both can be called signed out, since the Experts page is on the public
    landing site. Both return `tracks`, every track the expert serves in
    (`session_expert_profiles` drops and recreates itself for that). Safe to
    re-run. *(Run Nov 23, 2026, three times, each after a rolled-back test.)*
76. `supabase/drop_track_subtitle_sponsor.sql`: **drops the unused
    `sessions.track` and `sessions.sponsor` columns.** `track` was the old
    track a session belonged to, from before every session became a track;
    `sponsor` was a per-track note that no track used. Neither app reads
    them any more. Recreates `sessions_with_counts` without them and stops
    the edit-history trigger watching them. Safe to re-run. *(Run Nov 23,
    2026, after a rolled-back test: the view kept all 21 tracks and 12
    sign-ups, and signed-out visitors could still read it.)*

77. `supabase/summit_metrics_roster.sql`: **metrics leave out test accounts
    and carry names.** Redefines `fetch_summit_metrics()` (still admins
    only): every account on `public.test_accounts` (matched on the sign-in
    email in `auth.users`) and all its registrations are left out, and
    `test_accounts_excluded` says how many onboarded test accounts that was.
    Each person now also has `full_name`, `email` (no phone) and
    `expert_stage` (`verified` / `not_verified` for an expert who ticked
    BeAMentor, same rule as `fetch_expert_dashboard`, else null), for the
    website's roster of who signed up for which track. Older clients ignore
    the new keys. Safe to re-run. *(Run Dec 5, 2026, after a rolled-back
    test as an admin: 8 test accounts left out, no `@ehs.org` account in the
    result, experts 0 verified / 3 not verified once the two test experts
    dropped out; anon still cannot execute it.)*
78. `supabase/session_time_conflicts_fix.sql`: **the track editor's
    time-change warning, on the live database.** Defines
    `session_time_conflicts(id, start, end)` (who on the track would clash
    at the new time, with the clashing track and its time) and
    `notify_session_time_conflicts(id)` (a personal **Schedule change** note
    to each of them after the save) again. `session_participation_setup.sql`
    (step 24) defined them, but they were missing live, so both editors
    skipped the warning. Now they count the track's managers as well as its
    registrants, go through `schedule_time()` like the resolver, and use the
    current wording. Admins and the discipline's editors only (anyone else
    gets no rows, and notify is refused); anon cannot execute either. Run
    after `schedule_conflict_resolver.sql`. Safe to re-run. *(Tested Dec 10,
    2026 in a rolled-back transaction as an admin: moving a track onto
    another track's time found 2 people and sent 2 notes, its current time
    and a blank time found none, a participant got no rows and was refused.
    Run on the live database Dec 10, 2026: both defined, anon cannot
    execute, and all 38 tracks at their current times showed no clashes.)*
79. `supabase/admin_edit_expert_profile.sql`: **admins edit an expert's bio
    and photo** (website Expert verification, Dec 18, 2026). Adds
    `admin_edit_expert_profile(user, bio, photo_url)`: admins only, expert
    accounts only, sets `details.bio` and `details.photo_url` and nothing
    else (empty removes it; returns `not_expert` otherwise). The photo must be
    in that expert's own `expert_photos` folder. Also four "Admin ...
    expert_photos" storage policies so an admin can upload into, list and
    clean up any folder of the bucket. Run after `expert_beamentor.sql`. Safe
    to re-run. *(Tested Dec 18, 2026 in a rolled-back transaction: an admin's
    edit saved the trimmed bio and photo and kept the other details keys, a
    non-expert returned `not_expert`, an outside photo address and a
    non-admin caller were refused. Run on the live database Dec 18, 2026:
    the function is defined, anon cannot execute it, and all four policies
    are there.)*
80. `supabase/admin_edit_expert.sql`: **admins edit every field of an
    expert** (website Expert verification, Dec 19, 2026). Adds
    `admin_edit_expert(user, full_name, details)` and drops step 79's
    `admin_edit_expert_profile` (nothing else called it; its storage
    policies stay). Admins only, expert accounts only. `details` may hold
    only title, company, expertise, bio, phone, photo_url, linkedin_visible
    and linkedin_url; each key given is set (empty removes it), the rest of
    the profile is left alone. The name cannot be blank, the photo must be in
    the expert's own `expert_photos` folder, linkedin_visible is yes or no,
    and the link must be on linkedin.com. Run after step 79. Safe to re-run.
    *(Tested Dec 19, 2026 in a rolled-back transaction: an admin's edit set
    the name, title and LinkedIn, removed the blank phone and kept the other
    keys; a non-expert returned `not_expert`; an unknown key (`role`), a
    blank name, a non-LinkedIn link, an outside photo, a bad
    linkedin_visible and a non-admin caller were all refused, and the old
    function was gone. Run on the live database Dec 19, 2026: the function
    is defined as security definer, authenticated can execute it, anon
    cannot, and `admin_edit_expert_profile` is gone.)*
81. `supabase/expert_name_lock.sql`: **experts cannot change their own name**
    (website, Dec 19, 2026). A trigger on `profiles` keeps an expert's old
    name on any update unless the caller is an admin (`is_admin()`, which
    also covers `admin_edit_expert`), there is no signed-in user (SQL editor,
    service role), or the expert has no name yet. Other fields save as
    before. Safe to re-run. *(Tested Dec 19, 2026 in a rolled-back
    transaction: an expert's own rename was ignored while their title saved,
    an admin's rename through `admin_edit_expert` saved, and an expert with
    no name could add one. Run on the live database Dec 19, 2026: the
    trigger is there.)*
82. `supabase/team_accounts.sql`: **Team profiles in the database, linked to
    accounts** (website Team profiles page, Dec 19, 2026). Creates
    `public.team_members` (RLS on, no direct access) seeded with the
    website's 27 profiles (`on conflict do nothing`, so re-running never
    overwrites an edit), the public list `public_team_members()` (no account
    ids), `my_team_member()` and `edit_my_team_profile(bio, photo_url)` for a
    linked member (bio and photo only; the photo must be in their own
    `team_photos` folder or unchanged), the admin functions
    `admin_team_members()` (with the linked account and an exact-name
    suggestion), `admin_find_accounts(query)`,
    `admin_save_team_member(id, member)`, `admin_delete_team_member(id)` and
    `admin_link_team_member(id, user)` (one profile per account), and the
    public `team_photos` bucket with own-folder and admin policies. Run after
    step 81. Safe to re-run. *(Tested Dec 19, 2026 in a rolled-back
    transaction: 27 seeded, signed-out visitors read the list but not the
    table or anyone's own profile, 14 exact-name suggestions, create (with a
    unique id), update, link, the same account linked twice, a member's own
    bio and photo edit, and a member keeping a seeded photo all worked as
    intended; an unknown field, an outside photo, a bad section, a blank
    name, a bad link key, a photo in someone else's folder and every admin
    function called by a non-admin were refused. Run on the live database
    Dec 19, 2026: 27 profiles, none linked, the bucket public with its 8
    policies, signed-out visitors can call only `public_team_members()`, and
    nobody can read the table directly. Step 83 replaces its
    `admin_link_team_member`, so re-run 83 after any re-run of 82.)*
83. `supabase/team_link_notification.sql`: **linking a Team profile sends a
    notification** (website, Dec 19, 2026). Replaces
    `admin_link_team_member`: newly linking an account inserts a `notice`
    for that person, "You're on the Summit Team" / "Check your Team profile.
    You can change your bio and photo in Edit profile." The website and app
    open Edit profile's "Your Team profile" for a notice with exactly that
    title. Relinking the same account or unlinking sends nothing. Run after
    step 82. Safe to re-run. *(Tested Dec 19, 2026 in a rolled-back
    transaction: one link sent one notice, relinking and unlinking sent
    none, and a non-admin was refused. Run on the live database Dec 19,
    2026: the function sends the notice, signed-in users can call it and
    signed-out visitors cannot.)*
83. `supabase/expert_tracks_admin.sql`: **admins see and change an expert's
    tracks** (website Expert verification, Dec 19, 2026). Experts now pick
    tracks on a website sign-up step (through `register_for_session`, as
    before). Adds `admin_expert_tracks()` (every expert's expert
    registrations, with the track title) and
    `admin_set_expert_tracks(user, session_ids)`, which sets the expert's
    whole list in one transaction, so a move is one save. Admins only,
    expert accounts only (`not_expert` otherwise). An organizer's override:
    it works while website registration is closed and before BeAMentor is
    verified, clears a `session_removals` row for a track the admin puts them
    back on, and turns a spectator seat into an expert one. It still returns
    `full`, `managing`, `on_team`, `track_not_found` or, while
    `schedule_conflicts_on` is true, `conflict` (with both titles; checked
    against the expert's whole day afterwards) without changing anything.
    When something changed it posts the expert one personal notice, **Your
    tracks changed**, listing what was added and removed. anon cannot execute
    either. Run after `expert_beamentor.sql`. Safe to re-run. *(Tested Dec 19,
    2026 in a rolled-back transaction as the test admin on the test expert:
    adding two tracks saved and posted the notice; a move (one off, one on)
    saved with 1 added and 1 removed; an overlapping track returned
    `conflict`; a spectator seat became an expert seat; a removed track was
    re-added and its removal cleared; a full track returned `full`; the same
    list again changed nothing and posted no notice; a non-expert returned
    `not_expert`, an unknown track `track_not_found`; an empty list removed
    all four; both functions refused a non-admin. Nothing was left behind.
    Run on the live database Dec 19, 2026: both functions defined as security
    definer, authenticated can execute them, anon cannot.)*
84. `supabase/push_notifications.sql`: **push notifications** (Dec 20, 2026).
    Adds `device_tokens` (one row per phone; no policies, written only by
    `register_device_token(token, platform)` and
    `unregister_device_token(token)`, which signed-in users can call and anon
    cannot), `private.push_config` (the `send-push` URL, a secret generated in
    the database, and an `enabled` switch) and `private.push_cooldowns`. A
    statement-level trigger on `notifications` INSERT posts all the new rows
    for people with a phone saved to `send-push` in one pg_net call. The
    "Problem with the Google Sheet" notice pushes at most once per admin per
    30 minutes. A failure there never blocks the note. Run after
    `notifications_setup.sql` and `allowlist_sync_secret.sql`. Safe to
    re-run. Then do §3e. *(Run on the live database Dec 20, 2026.)*
85. `supabase/push_switch.sql`: **the Push notifications switch, and names in
    messages** (Dec 20, 2026). The push trigger now skips accounts with
    `profiles.notifications_enabled = false` (the Profile switch). Adds
    `private.fill_name` (`{first name}` / `{name}`), which step 91 uses, and
    `push_audience()`: who can get a push, for the push itself and every count
    shown before sending (Dec 24, 2026; steps 91 and 96 need it). Run
    after step 84. Safe to re-run. *(Run on the live database Dec 20, 2026 as
    `push_switch_and_sheet.sql`, which also had pushes from a Google Sheet;
    step 94 took those out.)*
86. `supabase/team_find_accounts_words.sql`: **the Team link search matches
    any word of the name** (website Team profiles, Dec 20, 2026). Replaces
    step 82's `admin_find_accounts`. The Link dialog fills in the profile's
    full name, and the old search needed that whole phrase, so "Sanika Kris"
    never found the account "Sanika K". Each word of 2 or more letters is now
    searched on its own in the name and email. The whole phrase still ranks
    first, then accounts whose name words match more searched words (an
    initial counts), then more words anywhere, then by name. At most 20,
    admins only. Run after step 82. Safe to re-run. *(Tested Dec 20, 2026 in
    a rolled-back transaction on the live database as an admin: "Sanika Kris"
    put Sanika K first, "Anvitha Logaprabakaran" found Anvitha L, an email
    still found its account, one letter returned nothing, and a non-admin was
    refused. Run on the live database Dec 20, 2026: the function is security
    definer, signed-in users can call it and signed-out visitors cannot.)*
87. `supabase/expert_beamentor_cleared.sql`: **Verify and BeAMentor
    cleared are two separate checks** (website Expert verification and the
    app's, Dec 20, 2026). Verify keeps `beamentor_verified_at` (the expert's
    profile and details look legit; it still puts them on the public pages)
    and its notice is now "Your expert profile is verified", saying it is
    not their BeAMentor clearance. New columns `beamentor_cleared_at` /
    `beamentor_cleared_by`, guarded like the other `beamentor_*` columns;
    `set_beamentor_cleared(user, cleared)` (admins only, no notice, logs
    `beamentor_cleared` / `beamentor_uncleared`); `fetch_expert_dashboard()`
    gains `beamentor_cleared_at` and `cleared_by_name` (dropped and
    recreated, since its columns change). The first run ticks BeAMentor
    cleared for experts already verified, who were checked on BeAMentor
    under the old rule; a re-run ticks nobody again. Run after
    `expert_beamentor.sql` and `activity_log_setup.sql`. Safe to re-run.
    *(Tested Dec 20, 2026 in a rolled-back transaction on the live database:
    the 2 verified experts were ticked, a non-admin was refused, an expert
    writing the column on their own profile changed nothing, tick and untick
    sent no notice, Verify left the tick off and sent the new notice, the
    activity log got both entries, and running the file twice ticked nobody
    extra. Run on the live database Dec 20, 2026: the 2 verified experts are
    ticked, `set_beamentor_cleared` is security definer, signed-in users can
    call it and signed-out visitors cannot, and `fetch_expert_dashboard`
    returns the two new columns.)*
88. `supabase/roster_no_tests_no_removal_block.sql`: **rosters leave out
    test accounts, and removing someone no longer blocks them** (Dec 20,
    2026). `fetch_session_roster` skips every account on
    `public.test_accounts` (matched on the sign-in email, as
    `fetch_summit_metrics` does), so test accounts are on no track's
    Participants, Spectators or Experts list. `remove_session_registration`
    still deletes the registration and sends the notice, but no longer writes
    `session_removals`; the `registrations_block_removed` trigger is dropped
    and `session_removals` is emptied, so anyone removed can sign up again.
    `fetch_session_removals` and `allow_back_to_session` stay (always empty).
    Run after steps for `roster_profile_details.sql` and
    `session_participant_removal.sql`. Safe to re-run. *(Tested Dec 20, 2026
    in a rolled-back transaction on the live database: trigger gone,
    `session_removals` empty; 2 test-account registrations exist to be left
    out. Run on the live database Dec 20, 2026: `session_removals` empty, the
    trigger gone, and `fetch_session_roster` filters on `test_accounts`.)*

89. `supabase/bug_report_snapshot_fix.sql`: **bug reports and feedback save
    again** (Dec 22, 2026). Step 76 dropped `sessions.track`, but
    `private.bug_report_snapshot` still read it, so `submit_bug_report` failed
    for everyone from Nov 23. Same function without that column
    (`bug_reports_setup.sql` is corrected too). Safe to re-run. *(Run on the
    live database Dec 22, 2026: a rolled-back test report failed before it and
    saved after it.)*
90. `supabase/one_time_emails.sql`: **the Email updates switch, and who got
    each one-time email** (Dec 22, 2026). Adds `profiles.email_updates` (on
    for everyone), the `one_time_emails` record, and three functions only the
    service role can call. The `one-time-email` and `email-unsubscribe`
    functions need it; secrets and steps are in
    [ONE_TIME_EMAILS.md](ONE_TIME_EMAILS.md). Safe to re-run. *(Run on the
    live database Dec 22, 2026.)*
91. `supabase/broadcasts.sql`: **notifications to everyone from the app**
    (Profile → Send a notification). Adds `broadcasts` and
    `broadcast_emails`, and five functions only the service role can call.
    Needs steps 85 and 90. Then deploy its function; it uses the email secrets
    already set:
    `supabase functions deploy broadcast --no-verify-jwt --use-api --project-ref dgrskmykbkvphnaasfzl`.
    Pushes stay off until `BROADCAST_PUSH` is `on`. Safe to re-run. *(Run on the
    live database and deployed Dec 22, 2026; pushes on since Dec 23.)*
92. `supabase/remove_student_ids.sql`: **student IDs are gone.** Deletes
    every `student_id` from `profiles.details` for good, and adds a trigger
    that drops it from later saves, because older app versions still ask.
    Then deploy `sync-hours-sheet`, which leaves that column blank, and upload
    `supabase/archie/knowledge.md` again. Safe to re-run. *(Run on the live
    database Dec 22, 2026: no `student_id` left on any profile.)*
93. `supabase/archie_questions.sql`: **what Archie asks at sign-up, for the
    app and the website** (Dec 23, 2026). Adds `archie_questions`, one row per
    question (14). Anyone can read it; it can only be changed from the
    dashboard. Safe to re-run: it never overwrites words changed later. See
    the README's **Archie sign-up**. *(Run on the live database Dec 23, 2026.)*
94. `supabase/remove_push_sheet.sql`: **no more pushes from a Google Sheet**
    (Dec 24, 2026). Drops the `push-sheet` cron job, `send_sheet_push` and
    `sheet_pushes`. Only for a database that ran the old step 85; run it with
    the new `push_switch.sql`, then
    `supabase functions delete push-sheet` and
    `supabase secrets unset PUSH_SHEET_ID`. *(Run on the live database Dec 24,
    2026, function and secret removed; no sheet push had ever gone out.)*
95. `supabase/notification_emails.sql`: **emails for Summit announcements, personal
    notices and the night-before schedule** (Dec 24, 2026). Adds
    `private.email_config` (the `off` / `test` / `on` switch),
    `notification_emails`, a trigger on `notifications` and the
    `notification-emails` cron job (every minute). Needs steps 84 and 90. Then
    `supabase functions deploy notification-email --no-verify-jwt --use-api --project-ref dgrskmykbkvphnaasfzl`;
    its secrets are already set by §3e and `broadcast`. Safe to re-run.
    *(Tested in an undone transaction on the live database: off queued
    nothing, test mode reached only the test account, an edited post was
    emailed with the new words, a deleted one not at all, rolling notices and
    broadcasts were left out, and the schedule was queued only from 6 to 7 PM
    the night before, for the 48 people with one. Run on the live database and
    deployed Dec 24, 2026, **in test mode for one account**; the version with
    no Unsubscribe and the foundation's address went live the same day, and
    after the organizer approved a sample of each kind it was turned **on for
    everyone**.)*
96. `supabase/announcement_reach.sql`: **how many people a post would reach**
    (Dec 24, 2026), for the review page before a post goes out. Only counts.
    Needs step 95. If who gets a post changes in `notify_from_announcement()` or
    `notification_email_audience()`, change it here too. Then
    `supabase functions deploy announcement-email --no-verify-jwt --use-api --project-ref dgrskmykbkvphnaasfzl`,
    and deploy that again whenever `notification-email/render.ts` or
    `_shared/email.ts` changes, so the preview stays the real email. Safe to
    re-run. *(In an undone transaction on the live database the count matched
    the notes and emails really queued, for Everyone and each discipline, and
    people who can't post there were refused. Run and deployed Dec 24, 2026;
    with steps 85 and 91 again that day for the push counts, checked the same
    way against the pushes really queued.)*
97. `supabase/eighth_grade_parents.sql`: **an 8th grader's parent details stay out
    of bug reports** (Dec 24, 2026). Run it before the website or an app build
    asks for them. Then run step 93's `archie_questions.sql` again, which only adds
    the three new parent questions. Safe to re-run. *(Both run on the live database Dec 24, 2026.)*
98. `supabase/notification_log.sql`: **every bell note, push and email in one
    table** (Dec 24, 2026), `notification_log`, for debugging; the README's
    **Every message in one table** says what's in it. Adds triggers on
    `notifications`, the three email tables and `auth.users` (sign-in codes;
    never the code), and copies in what was already sent. Needs steps 91 and
    95. Then run step 85's `push_switch.sql` again, which logs the pushes, and
    deploy the functions that report to it:
    `supabase functions deploy send-push broadcast announcement-email notification-email one-time-email bug-report-email --no-verify-jwt --use-api --project-ref dgrskmykbkvphnaasfzl`.
    Safe to re-run. *(Tested in an undone transaction on the live database: a
    post to everyone, a deleted post, a rewritten notice, a broadcast, retries,
    a deleted account, and a broken log, which stopped nothing. Run on the live
    database with step 85, and the six functions deployed, Dec 24, 2026: 236 earlier
    messages were copied in, and a push to a made-up phone was logged with
    Google's refusal. No real push or test email has gone through the new
    versions yet.)*
99. `supabase/delete_my_account.sql`: **EAF hears about deleted accounts**
    (Dec 26, 2026), and whether the person ticked "I'm interested in future EAF
    programs". Replaces `delete_my_account()` with one that takes
    `p_future_programs`; calls without it still work and mean no. Adds
    `deleted_account_emails`, where a row waits only until its email is sent,
    and a cron job every 5 minutes. Needs step 84. Deploy the function first:
    `supabase functions deploy deleted-account-email --no-verify-jwt --use-api --project-ref dgrskmykbkvphnaasfzl`,
    then run the file. It uses secrets that are already set. Safe to re-run.
    *(Function deployed, then run on the live database, Dec 26, 2026. The
    database's call reached the function with nothing waiting, and signed-out
    calls are refused. Tested before that in a local Postgres. No account has
    been deleted through it and no real email has been sent yet.)*
100. `supabase/content_reports_setup.sql`: **Report on a profile, a team
    project or a person** (Dec 27, 2026). Lets `bug_reports.kind` be `content`
    and adds `submit_content_report()`, which copies what was reported. Needs
    step 63. Deploy the email first, so the team gets the right one:
    `supabase functions deploy bug-report-email --no-verify-jwt --use-api --project-ref dgrskmykbkvphnaasfzl`,
    then run the file. Safe to re-run, and older apps don't notice.
    *(Function deployed, then run on the live database, Dec 27, 2026. A report
    there in an undone transaction worked, and signed-out calls are refused.
    Tested before that in a local Postgres: each kind of report, wrong ids,
    your own profile, someone who isn't on your team, and the limit of 10 an
    hour. No real report or email has been sent yet.)*
101. `supabase/team_exhibit_overlap.sql`: **people exhibiting as a team can add
    a track at the same time** (Dec 27, 2026). Adds `sessions.team_exhibit` (on
    for TechVerse's two exhibits), `register_for_session`'s
    `p_confirm_overlap`, `my_exhibit_teams()` and the notes to teammates. See
    the README's **Exhibiting as a team: the one overlap allowed**. It replaces
    live functions, so run it before the website that uses it, and run it again
    if an older file that defines `register_for_session` is ever re-run. Safe to
    re-run. *(Run on the live database Dec 27, 2026, after 47 checks there in an
    undone transaction: solo and team, both orders, managing, gaps, joining,
    leaving, going solo, moved tracks, the resolver, account deletion and who
    can call it. Then tried for real with two test accounts, since removed: the
    warning, the confirmed sign-up, the refusals, the bell notes and a push to
    one phone worked. Emails were queued, and undoing took the first one back;
    none was delivered, because test accounts are never emailed.)*
102. `supabase/summit_day_blocks.sql`: **the day's shared times** (Dec 28, 2026).
    Check-in, the keynote, lunch and closing, one row each, read by the website
    and the app. See the README's **The day's shared times**. Anyone can read
    it, signed in or not; only the dashboard can change it. Safe to re-run: it
    never overwrites a row that is there. *(Run on the live database Dec 28,
    2026, after a trial there in an undone transaction: signed-out and
    signed-in reads work, their changes and deletes are refused, and so are a
    one-digit hour and an end before its start.)*
103. `supabase/checkup_fixes.sql`: **fixes from the Dec 31, 2026 checkup.**
    Someone on a team with others can delete their account again (the notices
    to their teammates stopped it), deleting also clears their send records, a
    teammate with no name shows as "A teammate", joining with a code stops after
    10 wrong ones in 15 minutes, exhibit notes push at most 6 times in 10
    minutes, and a Team photo has to be one of ours. Replaces 12 live functions
    and edits no rows. Needs steps 98 to 101. Paste the whole file into the SQL
    editor and run it; the query at its end checks it. Works with every version
    of the app and the website. Safe to re-run. *(**Run on the live database Jan 1,
    2027**; the query at its end came back all true. Tested Dec 31, 2026 in a local Postgres made from the live tables,
    functions and triggers: 21 checks, run twice, plus deleting an account as a
    team member, an owner, the last one on a team, solo and as a volunteer.)*
104. `supabase/notice_wording.sql`: **the notices people get say "track" and
    "organizer"**, like the app and the website ("You're managing a track", "Your
    track starts within the hour."). Some still said "session" and "admin", and
    one had an em dash. Replaces 12 live functions with only those words changed,
    edits no rows. Needs step 103. Paste the whole file into the SQL editor and
    run it. Safe to re-run. *(**Not run on the live database yet.** Tested Jan 1,
    2027 in a local Postgres made from the live tables and functions: run twice
    after step 103, its 21 checks again, and assigning and unassigning a
    volunteer, which clears a notice with the old title too.)*

`session-reminders` cron job (Dec 20, 2026, run by hand, not in a file):
`select cron.schedule('session-reminders', '*/5 * * * *',
$$select public.queue_session_reminders()$$);` so session reminders reach
the bell, and push, with the app closed.

`qr_checkin_setup.sql` (step 42) was re-run on Nov 22, 2026. The live
database had an older version: no `fetch_checkin_stats`, no Realtime on
`summit_checkins`, and a front-desk list and QR scan that still included
never-onboarded accounts. Its read policy now uses the `(select ...)` form.

After this, sign in and build a schedule — it should persist across restarts
and devices. Everyone is a `participant` until the allowlist sync runs.

## 2. The two Google Sheets (volunteer/admin allowlist) — kept PRIVATE
Create two Google Sheets (leave them unpublished/private):

- **Volunteers** — columns, in order: `email`, `subtype`, `disciplines`,
  `can_edit_sessions`, `can_post_announcements`, `can_check_in_front_desk`.
  - `subtype`: `eaf_ambassador`, `parent_volunteer`, or `student_volunteer`.
  - `disciplines`: a comma/semicolon list of discipline ids
    (e.g. `techverse, robosphere`) or `all`/`*` (= every discipline) — mainly
    for EAF ambassadors who edit sessions.
  - the three capability columns take `TRUE`/`FALSE`/**blank**. Blank uses the
    subtype default (ambassadors get `can_edit_sessions` on; everything else
    off), so most rows only need `email` + `subtype` (+ `disciplines` for
    ambassadors). Set a cell `TRUE` to grant that capability to that person.
  - rooms and session assignments are **not** in the sheet — admins manage them
    in the app.
- **Admins** — column `email`.

From each sheet's URL note its **spreadsheet id** — the long token in
`https://docs.google.com/spreadsheets/d/<THIS>/edit`.

## 2b. Create a Google service account (read-only, private)
So the function can read the private sheets without any public link:
1. [Google Cloud Console](https://console.cloud.google.com) → create/pick a
   project → **APIs & Services → Enable APIs** → enable **Google Sheets API**.
2. **APIs & Services → Credentials → Create credentials → Service account.**
   Name it (e.g. `emerald-allowlist`); no roles needed. Create.
3. Open the service account → **Keys → Add key → Create new key → JSON.** A JSON
   file downloads — it contains `client_email` and `private_key`.
4. **Share both sheets** with that `client_email` as **Viewer** (the normal
   Share button). That's the only access it gets — read-only, just these sheets.

## 3. Deploy the sync Edge Function
Requires the [Supabase CLI](https://supabase.com/docs/guides/cli). The project
ref is the subdomain of `SUPABASE_URL` in your `env.json` (currently
`dgrskmykbkvphnaasfzl`). You can also deploy via the dashboard editor
(Edge Functions → Deploy a new function → Via editor → paste
`supabase/functions/sync-allowlist/index.ts`), set the secrets under
Edge Functions → Secrets, and **turn OFF "Verify JWT"** for the function. The
function checks a shared secret instead (`ALLOWLIST_SYNC_SECRET`, sent by the
cron as `x-sync-secret`; see step 53), and answers anything else with a 401.

```bash
supabase link --project-ref dgrskmykbkvphnaasfzl
supabase functions deploy sync-allowlist --no-verify-jwt   # it checks x-sync-secret itself
supabase secrets set \
  GOOGLE_SERVICE_ACCOUNT_EMAIL="<client_email from the JSON>" \
  GOOGLE_PRIVATE_KEY="<private_key from the JSON, keep the \n escapes>" \
  VOLUNTEERS_SHEET_ID="<volunteers spreadsheet id>" \
  ADMINS_SHEET_ID="<admins spreadsheet id>"
```

> The legacy secret names `MENTORS_SHEET_ID` / `MENTORS_RANGE` are still accepted
> as fallbacks, so an existing deployment keeps working; prefer the
> `VOLUNTEERS_*` names going forward.

Nothing here is public — the sheets stay private and only the service account
reads them. `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` are injected into the
function automatically (the service-role key is never in `env.json`; the app
only carries the publishable key). Optional overrides: `VOLUNTEERS_RANGE`
(default `A:F`), `ADMINS_RANGE` (default `A:A`).

Trigger it once to verify (`select private.flush_allowlist_sync();` in the SQL
editor, or `curl` its URL with the `x-sync-secret` header); it returns
`{ ok: true, volunteers: N, admins: M }` and fills `role_allowlist`. The
`pull-from-sheets` pg_cron job runs it every 5 minutes (set up by
`allowlist_sync_secret.sql`, step 53).

**Prune guard.** Anyone missing from a sheet is removed from `role_allowlist`
on the next sync, which drops their role. So the function won't remove anyone
from a role when that role's sheet reads back with no email rows (an emptied
or unshared sheet, a wrong id or range), or when the sheet has less than half
as many emails as the table and at least 5 fewer. It still adds and updates
everyone it did read, then answers `422` with
`{ ok: false, error: "The Admins sheet came back with no email rows, ..." }`,
which you'll see in the function logs every 5 minutes until the sheet is
fixed. The other role is checked on its own and still syncs normally. Every
admin also gets one Personal notice, "Problem with the Google Sheet", saying
which sheet, how many people would have lost access, and to tell Arjun to
check the sheet. It's posted once (not every 5 minutes), its text is kept
current while the problem lasts, and it's deleted after the next clean sync.
The same notice goes out, saying "The app couldn't read the Google Sheets",
when Google sign-in or a sheet read fails (bad key, sheet unshared or
deleted, Sheets API off). Nothing in `role_allowlist` changes then, and the
function answers `500` with Google's error. Posting the notice needs step 58;
if it fails, the sync's own result still stands and the response adds a
`notice_error` field (also in the function logs). If a big
drop is real (say, last year's volunteers cleared out), run
`supabase secrets set ALLOWLIST_ALLOW_BIG_DROP=true`, let one sync run, then
`supabase secrets unset ALLOWLIST_ALLOW_BIG_DROP`. An empty sheet is never
pruned; clear a role by hand in SQL if you truly mean it.

> **A repeating `404` in the function logs means the function isn't deployed at
> that URL** (the cron is firing, but there's nothing to hit). Deploy it, then
> the 404s stop.

To become an admin: add your email to the Admins sheet, wait for the next sync
(or Invoke it), then sign up / re-open onboarding and pick **Admin**.

## 3b. Test/dev login — "code emails" that bypass OTP (DEV PROJECT ONLY)
So you can test each privilege level without a real inbox, a **code email**
(e.g. `student-frontdesk@ehsacademics.org`) can sign in **without an emailed
OTP** and simulate that account. It still gets a **real Supabase session**, so
RLS, the role trigger, and every RPC behave exactly like production — the only
shortcut is the login. Permissions come from the Google Sheets as usual: put the
same mock emails in the Volunteers/Admins sheet with the roles/capabilities you
want to test. Make **one code email per scenario** to cover unique permissions.

> ⚠️ This is a login backdoor. Deploy it to your **dev project only** and never
> enable it in production. Since the website shares this backend and anyone can
> read the publishable key out of a web page, the function needs a **shared
> test-account password** (`DEV_LOGIN_PASSWORD`). A wrong password gets a `401`
> after a 1.5 s delay, and after 5 wrong passwords from one address in 15
> minutes (or 50 from anywhere in an hour) every attempt gets a `429` until
> they age out ([`dev_login_lockout.sql`](supabase/dev_login_lockout.sql); without
> that table the function still works, with no lockout). The sign-in screen first asks
> the function whether an email is a test account (so it knows to show the
> password box), which means anyone can find out that, say, `admin@ehs.org` is
> one; the password is what keeps them out. Every refused sign-in is logged
> (Edge Functions → dev-login → Logs).

1. **Create the table.** Run [`supabase/test_accounts_setup.sql`](supabase/test_accounts_setup.sql)
   and add your code emails (in the SQL, or in Table Editor → `test_accounts`).
   Add the **same emails** to the Volunteers/Admins sheets (and re-sync).
2. **Deploy the function** (dashboard editor, like sync-allowlist, or CLI):
   paste [`supabase/functions/dev-login/index.ts`](supabase/functions/dev-login/index.ts),
   deploy with **Verify JWT OFF**, and set two secrets:
   **`DEV_LOGIN_ENABLED=true`** (omit it in prod and the function refuses) and
   **`DEV_LOGIN_PASSWORD`**, the shared password (12+ characters; shorter or
   missing and the function refuses with `403`, the same as disabled). Set the
   secrets **before** deploying, so there's never a moment the function answers
   without a password. Share the password with testers directly, never in the
   repo, a sheet, or an announcement. To revoke it, set a new one; to turn test
   accounts off, `supabase secrets unset DEV_LOGIN_ENABLED`.
   ```bash
   supabase secrets set DEV_LOGIN_ENABLED=true DEV_LOGIN_PASSWORD="$(openssl rand -base64 18)"
   supabase functions deploy dev-login --no-verify-jwt
   ```
   (`openssl rand` makes a random one, or set a passphrase you choose instead.
   Supabase can't show it back to you: the dashboard and `secrets list` only
   show a hash. Keep your own copy somewhere private, such as the macOS
   keychain.)
3. **Build the app with the dev flag** (guard #2): add `"DEV_LOGIN": true` to
   your dev `env.json`, then run as usual
   (`flutter run --dart-define-from-file=env.json`). Without this flag the app
   never calls the function, so production builds are unaffected.
4. **Test:** on the sign-in screen, type a code email in the normal email box
   and tap **Continue with email**. Instead of sending a code, the screen asks for the
   test-account password; enter it and you're signed straight in as that
   account. Real emails get the normal emailed code. The website does the same
   behind `VITE_DEV_LOGIN=true` (see the README, "Website sync").

   **Request/response** (what both clients send, `POST /functions/v1/dev-login`):
   - `{ "email", "check": true }` → `200 { test: true | false }`. Sent when the
     person taps **Continue with email**; `true` means show the password box, `false`
     (or any error) means send the normal code.
   - `{ "email", "password" }` → `200 { test: true, otp, type }` (then
     `verifyOtp({ email, token: otp, type })`), `401` wrong email or password,
     `429` too many wrong passwords lately.
   - Either call: `403` disabled or no password set, `500` error (details in
     the function logs only).

## 3c. Archie — the AI assistant (`archie-chat`)
The **Archie** tab streams answers from the
[`archie-chat`](supabase/functions/archie-chat/index.ts) Edge Function, which
calls Claude (Anthropic API) with server-side web search/fetch and grounds it in
the live catalog, Summit announcements feed, and the caller's own schedule (read with the
caller's JWT, so RLS applies). Without it deployed, the tab shows *"Archie isn't
set up on this server yet."*

**Off on the live project since Dec 24, 2026.** Without the secret
`ARCHIE_ENABLED=true`, the function answers "Archie is coming soon." (503)
before reading the question, and nothing goes to Anthropic. Don't set it on the
live project before the steps in the README's **Archie chat** entry (privacy
policy first). Check it with a POST to the function: 503 means off.

1. **Get an Anthropic API key** (console.anthropic.com → API keys). It lives
   only in the function's secrets — never in `env.json` or the app.
2. *(Recommended)* run [`supabase/archie_setup.sql`](supabase/archie_setup.sql)
   — a per-user **daily question cap** (`archie_usage` + `archie_bump_usage`
   RPC). Without it Archie works but is uncapped. Once it's installed, a
   failed check (database error, timeout) refuses the question.
   Also run [`supabase/archie_history_setup.sql`](supabase/archie_history_setup.sql)
   for **saved chats** (step 26).
3. **Deploy + set secrets:**
   ```bash
   supabase functions deploy archie-chat --no-verify-jwt   # the function checks the session itself
   supabase secrets set ANTHROPIC_API_KEY="sk-ant-..."
   supabase secrets set ARCHIE_ENABLED=true   # off without it; see the note above first
   # optional: ARCHIE_MODEL (default claude-sonnet-5-5), ARCHIE_EFFORT (default medium),
   #           ARCHIE_DAILY_LIMIT (default 50)
   ```
   Or via the dashboard editor (paste `index.ts`, turn **Verify JWT OFF**, add
   the secrets under Edge Functions → Secrets).
4. **Upload the knowledge base** (the organizers' fact sheet Archie answers
   from before touching the web): run
   [`supabase/archie_knowledge_setup.sql`](supabase/archie_knowledge_setup.sql),
   then Dashboard → **Storage** → bucket **archie** → **Upload file** →
   [`supabase/archie/knowledge.md`](supabase/archie/knowledge.md), named
   exactly `knowledge.md`. **To update it:** edit the file in the repo, delete
   the old `knowledge.md` in the bucket (or upload with overwrite), and upload
   the new one. Archie picks it up within ~5 minutes — no redeploy. The
   function logs `archie_knowledge` with the size it loaded. HTML comments
   (`<!-- … -->`) in the file are editor notes and are stripped before Archie
   sees them.
5. **Test:** sign in, open the Archie tab, tap a starter. You should see
   "Searching the web…"/"Reading …" steps for web questions, the answer typing
   out, and source chips under it. Questions the knowledge base covers should
   answer with no web steps.

Cost note: every question is a paid model call (plus web searches). Prompt
caching is built in (see the function header); the daily cap and the
`ARCHIE_EFFORT` / `ARCHIE_MODEL` secrets are the remaining levers. Each model
call logs one `archie_usage` line (input / cache_read / cache_write / output
tokens, web searches) — check Edge Functions → archie-chat → Logs to see real
costs and confirm cache hits (`cache_read` > 0 from the second question on).

**After changing `index.ts`, redeploy** (secrets persist across deploys):
`supabase functions deploy archie-chat --no-verify-jwt`.

## 3d. Email through Resend (bug reports and sign-in codes)
Decided 2026-11-14: Resend sends the project's email, both the bug-report
emails and the sign-in codes (replacing the Google Workspace SMTP). Supabase
Auth's own email only covers sign-in messages, so bug reports go through the
`bug-report-email` function, and sign-in codes go through Resend's SMTP.

**New Resend account (2026-12-22).** Email moved to a new account on the Pro
plan: 50,000 emails a month, no daily cap, shared by bug reports and sign-in
codes. Only the keys changed, no code. What was done, and what is left:
- [x] `ehsacademics.org` is **Verified** in the new account. A domain can be
  active on only one Resend team.
- [x] The `RESEND_API_KEY` secret holds the new account's key (part 2).
- [x] The Auth SMTP password holds the new account's key (part 3). A sign-in
  code to a real organizer email arrived.
- [x] The email code is back on: `isEmailCodeSignInEnabled` (website). The app
  has no switch for it since Dec 26, 2026.
- [x] Bug reports #8 and #9 (2026-12-22, from a real account): the sender's
  copy arrived, and Resend accepted the team copy too (`email_error` null).
- [x] **Authentication → Rate Limits → emails per hour** raised. Supabase sets
  it to 30 an hour for the whole project when custom SMTP is turned on.
- [x] The old account's API keys are deleted.

DNS on 2026-12-22: `send.ehsacademics.org` is a CNAME to `send.forge.rmta.net`
(Forge, Resend's own sending servers), in place of the MX and SPF TXT below,
and `resend._domainkey` is a TXT. There is no `_dmarc` record. DNS can't show
which account the records belong to; the Resend dashboard can.

**1. Resend account and domain** (once):
1. Sign up at [resend.com](https://resend.com) with the team's account.
2. **Domains → Add domain** → `ehsacademics.org` (the Workspace domain).
3. Add the DNS records Resend shows at the domain's DNS host: a TXT for DKIM
   (`resend._domainkey`), and either an MX and a TXT (SPF) on the `send`
   subdomain or, on newer domains, one CNAME there.
   They don't touch the Workspace MX records, so normal mail keeps working.
   Optional: a DMARC TXT on `_dmarc` if the domain has none.
4. Wait for **Verified**, then **API Keys → Create** (Sending access, this
   domain). Copy it once; Resend won't show it again.

**2. Bug report emails.** `bug-report-email` is deployed (2026-11-14, with
`--no-verify-jwt` like the other functions; it checks the session itself),
and `BUG_REPORT_TO` (the team inbox that gets every ticket:
`support@ehsacademics.org` since 2026-11-14) and `SITE_URL`
(`https://emerald-summit.vercel.app`) are set. `SITE_URL` was for the team
email's "Open in Reports" link, which went on 2026-11-22 with the website's
reports page; the function no longer reads it. **Done 2026-11-14:** `RESEND_API_KEY` and `BUG_REPORT_FROM`
(`Emerald Summit '27 App <app@ehsacademics.org>`) are set, and test Bug #2 sent its
team email. All Resend mail, sign-in codes included, comes from
`app@ehsacademics.org`. To change either secret:
```bash
supabase secrets set --project-ref dgrskmykbkvphnaasfzl \
  RESEND_API_KEY="re_..." \
  "BUG_REPORT_FROM=Emerald Summit '27 App <app@ehsacademics.org>"
```
No redeploy needed. Until both are set the function answers
`{ ok: false, error: "email_not_configured" }`, the report is still saved,
and the website says the copy couldn't be emailed. It only emails the
caller's own sign-in address and `BUG_REPORT_TO`, once per report
(`emailed_at` is claimed in one update), so it can't send mail anywhere else.
A failed send is kept in `bug_reports.email_error`. To redeploy after a code
change: `supabase functions deploy bug-report-email --no-verify-jwt`.

**3. Sign-in codes** (switched 2026-11-14, sender name set the same day). Dashboard → **Authentication → Emails → SMTP
Settings** (keep Custom SMTP on), replace the Workspace values with:
- Host `smtp.resend.com`, port `465`
- Username `resend`, password: the Resend API key (a separate key just for
  Auth is fine)
- Sender email `app@ehsacademics.org` (any address on the verified
  domain), sender name `Emerald Summit '27 App` (the same name the bug-report emails use)

Then sign in with a real email once to check the code arrives. The email
templates (both with `{{ .Token }}`) don't change.

**Sign-in codes in the Summit's email design** (*not done yet*). Dashboard →
**Authentication → Emails → Templates**. In both **Confirm signup** and
**Magic Link**, replace the message body with
[sign_in_code.html](supabase/email_templates/sign_in_code.html) and save. Keep
a copy of the old text first. Then sign in with a code once to check it.

## 3e. Push notifications (`send-push`)

Firebase project `emerald-summit`: the APNs key (.p8) goes under Cloud
Messaging, in the iOS app **Emerald Summit iOS (EHS)**, with Team ID
`VLP4K2U3Z4`, and the app's config files come from `flutterfire configure`.
After step 84:

```bash
supabase db query --linked "select secret from private.push_config"
supabase secrets set PUSH_WEBHOOK_SECRET=<that value>
supabase secrets set FCM_SERVICE_ACCOUNT="$(cat <firebase-service-account>.json)"
supabase functions deploy send-push --no-verify-jwt   # it checks x-push-secret itself
```

Keep the service-account JSON out of git. Until the deploy, the trigger's
calls fail quietly. To pause every push:
`update private.push_config set enabled = false;`. The function's logs show
how many pushes went out, failed, or hit a token FCM no longer knows (those
rows are deleted). Test on a real iPhone from a TestFlight build.

## 3f. Sign in with Apple (`apple-revoke`)

*Set up Dec 24, 2026:* all five steps, with Key ID `Z6MH5BSUPS` (the push key is
a separate one). *Not yet tried on a real iPhone.* The button shows only in a
build with `"APPLE_SIGN_IN": true`.

1. **Apple Developer → Identifiers → `org.ehsacademics.summit`:** tick **Sign
   In with Apple** and save.
2. **Apple Developer → Keys → +:** tick **Sign In with Apple**, choose that app
   and download the `.p8` file. Apple lets you download it once. Keep it out of
   git and chat.
3. **Supabase → Authentication → Sign In / Providers → Apple:** turn it on and
   put `org.ehsacademics.summit` in **Client IDs**. The secret stays empty; it
   is only for Apple sign-in on a website.
4. The function that ends Apple's connection when an account is deleted:

   ```bash
   supabase secrets set APPLE_KEY_ID=<the key's ID>
   supabase secrets set APPLE_PRIVATE_KEY="$(cat <AuthKey file>.p8)"
   supabase functions deploy apple-revoke --no-verify-jwt   # it checks the session itself
   ```

5. **Apple Developer → Services → Sign in with Apple for Email Communication:**
   add the domain `ehsacademics.org` and the sender `app@ehsacademics.org`.
   Without this, sign-in codes and Summit announcements never reach people who
   hide their email.

Then on a real iPhone: sign in with Hide My Email, get a code on the website
with the address shown in Profile, and delete the account. The app should be
gone from Settings → your name → Sign in with Apple.

## 3g. The App Store reviewer's account

Apple's reviewers can't open an emailed code. `app-review@ehsacademics.org`
(`appReviewEmail` in `supabase_config.dart`) gets a password box in every
build. It is a plain participant with its own password, through Supabase's
password sign-in; it is not the shared test-account password and does not use
`DEV_LOGIN`. It is on `test_accounts`, so metrics, rosters and emails skip it.

```bash
python3 tool/create_review_account.py
```

This makes the account, or gives it a new password, and writes that to the
gitignored `env.review.json`. Run it again before each submission.

## 3h. Google sign-in on Android (`org.ehsacademics.summit`)

*Not done yet.* Google checks an Android app by its package name and the
fingerprint (SHA-1) of the key that signed it. The new name needs its own
clients. Email sign-in works without this.

Do it in the Google Cloud project that already has the Web and iPhone clients
(the TIOA Inspires account), under **APIs & Services → Credentials → Create
credentials → OAuth client ID → Android**. Make one client for each fingerprint,
all with the package name `org.ehsacademics.summit`:

| Client | Where the SHA-1 comes from | For |
| --- | --- | --- |
| Android (Google Play) | Play Console → your app → **App integrity → App signing**, after the first upload | everyone who installs from Google Play |
| Android (upload key) | `43:4C:7B:48:75:3D:47:04:1C:38:38:A1:19:F9:92:66:81:41:F6:D6` (not secret; `tool/build_google_play.sh` prints it) | a build put on a phone by cable |

Then add both client IDs to the **end** of Supabase → Authentication → Sign In /
Providers → Google → Client IDs. Leave the ones already there, Web first. The
app needs no new build for this. Keep the old Android client until nobody uses
the old APK.

## 4. Verify Realtime
Dashboard → Database → Replication → ensure `announcements` is in the
`supabase_realtime` publication (step 8's SQL adds it). With two devices signed
in, an admin posting an announcement should update the other's Summit announcements feed live
and show the in-app banner.

## Push notifications
Built; see step 84 and §3e, and the README's **Push notifications**.
