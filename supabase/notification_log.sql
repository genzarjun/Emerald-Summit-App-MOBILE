-- notification_log.sql: every message the Summit sends, in one table, for
-- finding out what someone got and why something didn't arrive. Run AFTER
-- notification_emails.sql and broadcasts.sql, then run push_switch.sql again
-- (its trigger logs the pushes). Safe to re-run.
--
-- public.notification_log has one row per message, per person, per channel. A
-- Summit announcement to 300 people is 300 bell rows, 300 push rows and 300
-- email rows. Look at it in the dashboard's Table Editor or with the queries at
-- the bottom. The apps can't read it.
--
--   at               when it was written or queued
--   channel          bell, push or email
--   type             announcement  a Summit announcement
--                    notice        a personal one (track, team, approval...)
--                    reminder      a session starts within the hour
--                    schedule      the night-before email
--                    broadcast     Send a notification
--                    one_time      a one-time email; title is the campaign
--                    bug_report    a report's copy, or the team's email
--                    sign_in_code  the email with a code (never the code)
--                    test          "Email me a test" and the other test modes
--   status           pending  waiting to go out
--                    sending  handed to Google or Resend with no clear answer,
--                             so it may have gone out
--                    sent     Google or Resend took it (for the bell: it's
--                             there). Not proof that it was seen: an email can
--                             still bounce or land in spam
--                    failed   turned down; detail says why
--                    skipped  not sent; detail says why
--   title, body      what they got, with their own name filled in. For the
--                    email of a post or notice, the bell's words. The HTML of a
--                    Send a notification email is in `broadcasts`
--   resend_id        look it up in Resend to see if it was delivered. Notices
--                    that went out in one email share it
--   source           the table or function it came from; source_id its row
--
-- A deleted post or session keeps its rows here. A deleted account takes its
-- rows with it, like activity_log. A logging error never stops a message.
--
-- Not in here: pushes and test emails from before this was first run (nothing
-- recorded them), and older sign-in codes (only each account's last ones were
-- known).

create table if not exists public.notification_log (
  id              bigint generated always as identity primary key,
  at              timestamptz not null default now(),
  channel         text not null check (channel in ('bell', 'push', 'email')),
  type            text not null,
  status          text not null
                  check (status in ('pending', 'sending', 'sent', 'failed', 'skipped')),
  person          text,
  email           text,
  title           text not null default '',
  body            text not null default '',
  detail          text,
  sent_at         timestamptz,
  user_id         uuid references auth.users (id) on delete cascade,
  announcement_id uuid,  -- no foreign key: the row outlives the post
  resend_id       text,
  source          text not null,
  source_id       text
);

create index if not exists notification_log_at_idx     on public.notification_log (at desc);
create index if not exists notification_log_user_idx   on public.notification_log (user_id, at desc);
create index if not exists notification_log_source_idx on public.notification_log (source_id);

alter table public.notification_log enable row level security;
revoke all on public.notification_log from public, anon, authenticated, service_role;

-- 1. The bell --------------------------------------------------------------------
-- A note from Send a notification is a plain notice, written in the same
-- transaction as its broadcast, so the two times are equal.
create or replace function private.log_notes(p_ids uuid[], p_detail text default null)
returns void
language sql volatile security definer
set search_path = ''
as $$
  insert into public.notification_log
    (at, channel, type, status, person, email, title, body, detail, sent_at,
     user_id, announcement_id, source, source_id)
  select t.at, 'bell',
         case when n.kind = 'notice' and n.announcement_id is null
                   and exists (select 1 from public.broadcasts b
                                where b.created_at = n.created_at and b.push_title is not null)
              then 'broadcast' else n.kind end,
         'sent', nullif(btrim(p.full_name), ''), u.email, n.title, n.body, p_detail, t.at,
         n.user_id, n.announcement_id, 'notifications', n.id::text
    from public.notifications n
    join auth.users u on u.id = n.user_id
    left join public.profiles p on p.id = n.user_id
    cross join lateral (select case when p_detail is null then n.created_at else now() end as at) t
   where n.id = any (p_ids);
$$;
revoke all on function private.log_notes(uuid[], text) from public, anon, authenticated;

create or replace function private.log_new_notifications()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
begin
  perform private.log_notes((select array_agg(n.id) from new_rows n));
  return null;
exception when others then
  raise warning 'log_new_notifications failed: %', sqlerrm;
  return null;
end;
$$;
revoke all on function private.log_new_notifications() from public, anon, authenticated;

drop trigger if exists log_new_notifications on public.notifications;
create trigger log_new_notifications
  after insert on public.notifications
  referencing new table as new_rows
  for each statement execute function private.log_new_notifications();

-- The admins' rolling notices change in place and show as unread again.
create or replace function private.log_rewritten_notification()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
begin
  perform private.log_notes(array[new.id], 'The same note with new words. No new push or email.');
  return null;
exception when others then
  raise warning 'log_rewritten_notification failed: %', sqlerrm;
  return null;
end;
$$;
revoke all on function private.log_rewritten_notification() from public, anon, authenticated;

drop trigger if exists log_rewritten_notification on public.notifications;
create trigger log_rewritten_notification
  after update of title, body on public.notifications
  for each row when ((old.title, old.body) is distinct from (new.title, new.body))
  execute function private.log_rewritten_notification();

-- 2. Pushes ------------------------------------------------------------------------
-- Called by private.push_new_notifications() (push_switch.sql) with every new
-- note, and the ones it is sending to send-push.
create or replace function private.log_pushes(p_all uuid[], p_queued uuid[])
returns void
language sql volatile security definer
set search_path = ''
as $$
  insert into public.notification_log
    (at, channel, type, status, person, email, title, body, detail,
     user_id, announcement_id, source, source_id)
  select l.at, 'push', l.type,
         case when q.queued then 'sending' else 'skipped' end,
         l.person, l.email, l.title, l.body,
         case when q.queued then null
              when not exists (select 1 from private.push_config c where c.enabled)
                then 'Pushes are paused (private.push_config)'
              when not exists (select 1 from public.device_tokens t where t.user_id = l.user_id)
                then 'No phone signed in to the app'
              when p.notifications_enabled is false
                then 'Push notifications are off in their Profile'
              else 'At most one push every 30 minutes for this notice'
         end,
         l.user_id, l.announcement_id, l.source, l.source_id
    from public.notification_log l
    left join public.profiles p on p.id = l.user_id
    cross join lateral (
      select l.source_id = any (coalesce(p_queued, '{}')::text[]) as queued) q
   where l.source = 'notifications' and l.channel = 'bell'
     and l.source_id = any (p_all::text[]);
$$;
revoke all on function private.log_pushes(uuid[], uuid[]) from public, anon, authenticated;

-- What send-push heard back: [{ "id": the note's id, "status", "detail" }].
-- With no answer from send-push at all, the rows stay "sending".
create or replace function public.record_pushes(p_results jsonb)
returns void
language sql volatile security definer
set search_path = ''
as $$
  update public.notification_log l
     set status = r.status, detail = r.detail,
         sent_at = case when r.status = 'sent' then now() end
    from jsonb_to_recordset(p_results) as r (id text, status text, detail text)
   where l.source_id = r.id and l.source = 'notifications'
     and l.channel = 'push' and l.status = 'sending';
$$;
revoke all on function public.record_pushes(jsonb) from public, anon, authenticated;
grant execute on function public.record_pushes(jsonb) to service_role;

-- 3. Emails that have a table ----------------------------------------------------------
-- notification_emails, broadcast_emails and one_time_emails keep each email's
-- status. These follow them.
create or replace function private.email_source_id(p_table text, r jsonb)
returns text
language sql immutable
set search_path = ''
as $$
  select case p_table
           when 'broadcast_emails' then (r ->> 'broadcast_id') || '/' || (r ->> 'email')
           when 'one_time_emails' then (r ->> 'campaign') || '/' || (r ->> 'email')
           else r ->> 'id' end;
$$;

create or replace function private.email_detail(r jsonb)
returns text
language sql immutable
set search_path = ''
as $$
  select coalesce(r ->> 'error', case when r ->> 'status' = 'skipped' then
    case when r ? 'broadcast_id' then 'Email updates are off, or the account can''t be emailed'
         when r ->> 'kind' = 'schedule' then 'Nothing on their schedule, too late, or the account can''t be emailed'
         else 'More than a day late, or the account can''t be emailed (a test account, or an address never confirmed)'
    end end);
$$;

create or replace function private.log_email_row(p_table text, r jsonb)
returns void
language sql volatile security definer
set search_path = ''
as $$
  insert into public.notification_log
    (at, channel, type, status, person, email, title, body, detail, sent_at,
     user_id, announcement_id, resend_id, source, source_id)
  select coalesce((r ->> 'created_at')::timestamptz, (r ->> 'claimed_at')::timestamptz, now()),
         'email',
         case p_table when 'broadcast_emails' then 'broadcast'
                      when 'one_time_emails' then 'one_time'
                      else case r ->> 'kind' when 'post' then 'announcement' else r ->> 'kind' end end,
         r ->> 'status',
         nullif(btrim(p.full_name), ''),
         coalesce(r ->> 'email', u.email),
         coalesce(case
           when p_table = 'broadcast_emails' then
             (select private.fill_name(b.subject, r ->> 'full_name') from public.broadcasts b
               where b.id = (r ->> 'broadcast_id')::uuid)
           when p_table = 'one_time_emails' then r ->> 'campaign'
           when r ->> 'kind' = 'schedule' then 'Their schedule for ' || (r ->> 'schedule_date')
           else r ->> 'title' end, ''),
         coalesce(r ->> 'body', ''),
         private.email_detail(r),
         (r ->> 'sent_at')::timestamptz,
         u.id, (r ->> 'announcement_id')::uuid, r ->> 'resend_id',
         p_table, private.email_source_id(p_table, r)
    from auth.users u
    left join public.profiles p on p.id = u.id
   where u.id = (r ->> 'user_id')::uuid;
$$;

create or replace function private.log_email_change()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
declare
  r jsonb;
begin
  if tg_op = 'INSERT' then
    perform private.log_email_row(tg_table_name, to_jsonb(new));
  elsif tg_op = 'UPDATE' then
    r := to_jsonb(new);
    update public.notification_log l
       set status = r ->> 'status', detail = private.email_detail(r),
           sent_at = (r ->> 'sent_at')::timestamptz, resend_id = r ->> 'resend_id'
     where l.source_id = private.email_source_id(tg_table_name, r)
       and l.source = tg_table_name;
  else
    update public.notification_log l
       set status = 'skipped', detail = 'Deleted before it went out'
     where l.source_id = private.email_source_id(tg_table_name, to_jsonb(old))
       and l.source = tg_table_name and l.status = 'pending';
  end if;
  return null;
exception when others then
  raise warning 'log_email_change failed: %', sqlerrm;
  return null;
end;
$$;

revoke all on function private.email_source_id(text, jsonb) from public, anon, authenticated;
revoke all on function private.email_detail(jsonb) from public, anon, authenticated;
revoke all on function private.log_email_row(text, jsonb) from public, anon, authenticated;
revoke all on function private.log_email_change() from public, anon, authenticated;

drop trigger if exists log_email_change on public.notification_emails;
create trigger log_email_change
  after insert or update or delete on public.notification_emails
  for each row execute function private.log_email_change();
drop trigger if exists log_email_change on public.broadcast_emails;
create trigger log_email_change
  after insert or update or delete on public.broadcast_emails
  for each row execute function private.log_email_change();
drop trigger if exists log_email_change on public.one_time_emails;
create trigger log_email_change
  after insert or update or delete on public.one_time_emails
  for each row execute function private.log_email_change();

-- 4. Emails with no table: tests and report copies ------------------------------------
-- The functions call this once Resend has answered (_shared/log.ts).
create or replace function public.log_email(
  p_type text, p_source text, p_email text, p_title text,
  p_user_id uuid default null, p_resend_id text default null,
  p_error text default null, p_source_id text default null)
returns void
language sql volatile security definer
set search_path = ''
as $$
  insert into public.notification_log
    (channel, type, status, person, email, title, detail, sent_at, user_id,
     resend_id, source, source_id)
  values ('email', p_type, case when p_error is null then 'sent' else 'failed' end,
          (select nullif(btrim(p.full_name), '') from public.profiles p where p.id = p_user_id),
          p_email, p_title, p_error, case when p_error is null then now() end,
          p_user_id, p_resend_id, p_source, p_source_id);
$$;
revoke all on function public.log_email(text, text, text, text, uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.log_email(text, text, text, text, uuid, text, text, text) to service_role;

-- 5. Sign-in codes ------------------------------------------------------------------------
-- Supabase Auth sends these itself, and stamps the account once the email is
-- handed over. A test account's stamp changes with no email (dev-login).
create or replace function private.log_code(
  p_user_id uuid, p_email text, p_at timestamptz, p_source_id text)
returns void
language sql volatile security definer
set search_path = ''
as $$
  insert into public.notification_log
    (at, channel, type, status, person, email, title, sent_at, user_id, source, source_id)
  select p_at, 'email', 'sign_in_code', 'sent',
         (select nullif(btrim(p.full_name), '') from public.profiles p where p.id = p_user_id),
         p_email, 'Sign-in code', p_at, p_user_id, 'auth', p_source_id
   where p_at is not null
     and not exists (select 1 from public.test_accounts t
                      where lower(btrim(t.email)) = lower(btrim(p_email)));
$$;
revoke all on function private.log_code(uuid, text, timestamptz, text) from public, anon, authenticated;

create or replace function private.log_sign_in_code()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
begin
  if new.confirmation_sent_at is distinct from old.confirmation_sent_at then
    perform private.log_code(new.id, new.email, new.confirmation_sent_at, 'confirmation');
  end if;
  if new.recovery_sent_at is distinct from old.recovery_sent_at then
    perform private.log_code(new.id, new.email, new.recovery_sent_at, 'recovery');
  end if;
  return null;
exception when others then
  -- Signing in must never fail because of the log.
  raise warning 'log_sign_in_code failed: %', sqlerrm;
  return null;
end;
$$;
revoke all on function private.log_sign_in_code() from public, anon, authenticated;

drop trigger if exists log_sign_in_code on auth.users;
create trigger log_sign_in_code
  after update on auth.users
  for each row when (new.confirmation_sent_at is distinct from old.confirmation_sent_at
                     or new.recovery_sent_at is distinct from old.recovery_sent_at)
  execute function private.log_sign_in_code();

-- 6. What was sent before this file ----------------------------------------------------------
-- Only what isn't in the log yet, so a re-run adds nothing twice.
select private.log_notes(array_agg(n.id order by n.created_at))
  from public.notifications n
 where not exists (select 1 from public.notification_log l
                    where l.source_id = n.id::text and l.source = 'notifications');

select count(private.log_email_row(e.t, e.r))
  from (select 'notification_emails' t, to_jsonb(x) r from public.notification_emails x
        union all select 'broadcast_emails', to_jsonb(x) from public.broadcast_emails x
        union all select 'one_time_emails', to_jsonb(x) from public.one_time_emails x) e
 where not exists (select 1 from public.notification_log l
                    where l.source_id = private.email_source_id(e.t, e.r) and l.source = e.t);

select count(private.log_code(c.id, c.email, c.at, c.what))
  from (select id, email, confirmation_sent_at at, 'confirmation' what from auth.users
        union all select id, email, recovery_sent_at, 'recovery' from auth.users) c
 where c.at is not null
   and not exists (select 1 from public.notification_log l
                    where l.user_id = c.id and l.source = 'auth'
                      and l.source_id = c.what and l.at = c.at);

-- Copies of reports that certainly went out. Whether the team got theirs wasn't kept.
insert into public.notification_log
  (at, channel, type, status, person, email, title, sent_at, user_id, source, source_id)
select b.emailed_at, 'email', 'bug_report', 'sent', nullif(btrim(p.full_name), ''), u.email,
       case b.kind when 'feedback' then 'Feedback #' else 'Bug #' end || b.ticket_no || ': their copy',
       b.emailed_at, u.id, 'bug_reports', b.id::text
  from public.bug_reports b
  join auth.users u on u.id = b.user_id
  left join public.profiles p on p.id = u.id
 where b.email_copy and b.emailed_at is not null and b.email_error is null
   and not exists (select 1 from public.notification_log l
                    where l.source_id = b.id::text and l.source = 'bug_reports');

-- Checks, any time. Times are Pacific.
--
-- The latest, one line per message instead of one per person:
--   select max(at) at time zone 'America/Los_Angeles' as at, channel, type, title,
--          status, detail, count(*) as people
--     from public.notification_log
--    group by date_trunc('minute', at), channel, type, title, status, detail
--    order by 1 desc limit 50;
--
-- Everything one person got:
--   select at at time zone 'America/Los_Angeles' as at, channel, type, status, title, detail
--     from public.notification_log where email = 'someone@example.com' order by id desc;
--
-- What went wrong, or never got an answer:
--   select * from public.notification_log
--    where status = 'failed' or (status in ('pending', 'sending') and at < now() - interval '15 minutes')
--    order by at desc;
