-- notification_emails.sql: emails that go with the bell. Run AFTER
-- push_notifications.sql and one_time_emails.sql (the Email updates switch).
-- Needs pg_net and pg_cron. Safe to re-run.
--
-- Three kinds:
--   post      a News post, to everyone who gets its bell note. Waits 2
--             minutes, so a post deleted or fixed right away isn't emailed
--             with the mistake.
--   notice    a personal notice (track, team and approval changes). Waits 5
--             minutes, and everything waiting for one person goes in one
--             email. The admins' rolling notices (sheet problems, experts
--             waiting) send none.
--   schedule  each person's tracks for the day, at 6 PM Pacific the night
--             before summit_settings.summit_date. Only people with a schedule.
-- Session reminders (an hour before) are bell and push only. So is a push
-- from Send a notification, which has its own email.
--
-- Notices and the schedule are about the person's own day, an essential part
-- of the app: they go out even with Email updates off and have no Unsubscribe.
-- Posts are news to many people, so they skip anyone with it off. Nobody is
-- emailed on a test account, a banned or deleted one, or at an address never
-- confirmed (public.notification_email_audience).
--
-- The switch: private.email_config.mode
--   off   nothing is queued or sent (the default)
--   test  only the accounts in test_users
--   on    everyone
-- Rows are queued only while the switch covers that person, so turning it on
-- doesn't send out old notices:
--   update private.email_config set mode = 'on';
--
-- A cron job calls the notification-email function every minute when
-- something is due, with the secret send-push uses (private.push_config).
--   supabase functions deploy notification-email --no-verify-jwt --use-api

create table if not exists private.email_config (
  id         boolean primary key default true check (id),
  mode       text not null default 'off' check (mode in ('off', 'test', 'on')),
  test_users uuid[] not null default '{}'
);
alter table private.email_config enable row level security;
insert into private.email_config (id) values (true) on conflict (id) do nothing;

create table if not exists public.notification_emails (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null references auth.users (id) on delete cascade,
  kind            text not null check (kind in ('post', 'notice', 'schedule')),
  -- A deleted post takes its unsent emails with it.
  announcement_id uuid references public.announcements (id) on delete cascade,
  schedule_date   date,
  title           text not null default '',
  body            text not null default '',
  status          text not null default 'pending'
                  check (status in ('pending', 'sending', 'sent', 'failed', 'skipped')),
  send_after      timestamptz not null default now(),
  created_at      timestamptz not null default now(),
  claimed_at      timestamptz,
  sent_at         timestamptz,
  resend_id       text,
  error           text
);
-- pending: waiting. sending: handed to Resend with no clear answer, so it may
-- have gone out; never retried on its own. sent: Resend accepted it. failed:
-- Resend refused this address or email. skipped: a post with Email updates
-- off, no schedule left, or too late to be useful.

create unique index if not exists notification_emails_one_per_announcement
  on public.notification_emails (user_id, announcement_id) where announcement_id is not null;
create unique index if not exists notification_emails_one_schedule
  on public.notification_emails (user_id, schedule_date) where kind = 'schedule';
create index if not exists notification_emails_waiting
  on public.notification_emails (send_after) where status = 'pending';
create index if not exists notification_emails_announcement_idx
  on public.notification_emails (announcement_id);

alter table public.notification_emails enable row level security;
revoke all on public.notification_emails from public, anon, authenticated;
grant select on public.notification_emails to service_role;

-- 1. Bell notes -> waiting emails ----------------------------------------------
create or replace function private.queue_notification_emails()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
declare
  cfg private.email_config%rowtype;
begin
  select * into cfg from private.email_config where id;
  if not found or cfg.mode = 'off' then
    return null;
  end if;

  insert into public.notification_emails
    (user_id, kind, announcement_id, title, body, send_after)
  select n.user_id,
         case n.kind when 'announcement' then 'post' else 'notice' end,
         n.announcement_id, n.title, n.body,
         now() + case n.kind when 'announcement' then interval '2 minutes'
                             else interval '5 minutes' end
    from new_rows n
   where (cfg.mode = 'on' or n.user_id = any (cfg.test_users))
     and case n.kind
           when 'announcement' then n.announcement_id is not null
           -- A push from Send a notification is a notice with no announcement.
           when 'notice' then (n.announcement_id is not null
                               or n.title = 'You''re on the Summit Team')
                          and n.title <> 'Problem with the Google Sheet'
                          and n.title not like 'Experts waiting for %'
           else false
         end
  on conflict do nothing;
  return null;
exception
  -- An email problem never blocks the note itself.
  when others then
    raise warning 'queue_notification_emails failed: %', sqlerrm;
    return null;
end;
$$;
revoke all on function private.queue_notification_emails() from public, anon, authenticated;

drop trigger if exists queue_notification_emails on public.notifications;
create trigger queue_notification_emails
  after insert on public.notifications
  referencing new table as new_rows
  for each statement execute function private.queue_notification_emails();

-- 2. The night-before schedule ---------------------------------------------------
-- One row per person with something on their day. Runs from 6 to 7 PM, so a
-- short outage at 6 doesn't lose it. p_now is for testing.
create or replace function private.queue_schedule_emails(p_now timestamptz default now())
returns int
language plpgsql security definer
set search_path = ''
as $$
declare
  cfg     private.email_config%rowtype;
  v_local timestamp := p_now at time zone 'America/Los_Angeles';
  v_day   date;
  v_count int;
begin
  select * into cfg from private.email_config where id;
  select summit_date into v_day from public.summit_settings;
  if cfg.mode is null or cfg.mode = 'off' or v_day is null
     or v_local < v_day - 1 + time '18:00' or v_local >= v_day - 1 + time '19:00' then
    return 0;
  end if;

  insert into public.notification_emails (user_id, kind, schedule_date)
  select p.user_id, 'schedule', v_day
    from (select r.user_id from public.registrations r
          union
          select v.user_id from public.session_volunteers v) p
   where cfg.mode = 'on' or p.user_id = any (cfg.test_users)
  on conflict do nothing;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;
revoke all on function private.queue_schedule_emails(timestamptz) from public, anon, authenticated;

-- 3. Claiming and recording, for the function -------------------------------------
-- public.broadcast_audience without the Email updates rule, which only posts
-- follow. Keep the other rules the same in both.
create or replace function public.notification_email_audience()
returns table (user_id uuid, email text, full_name text, email_updates boolean)
language sql stable security definer
set search_path = ''
as $$
  select distinct on (lower(btrim(u.email)))
         u.id,
         lower(btrim(u.email)),
         coalesce(nullif(btrim(p.full_name), ''),
                  nullif(btrim(u.raw_user_meta_data ->> 'full_name'), ''),
                  nullif(btrim(u.raw_user_meta_data ->> 'name'), '')),
         p.email_updates
    from auth.users u
    join public.profiles p on p.id = u.id
   where btrim(coalesce(u.email, '')) <> ''
     and u.email_confirmed_at is not null
     and u.deleted_at is null
     and (u.banned_until is null or u.banned_until < now())
     and not exists (select 1 from public.test_accounts t
                      where lower(btrim(t.email)) = lower(btrim(u.email)))
   order by lower(btrim(u.email)), u.created_at;
$$;

-- Takes the next emails to send. Two runs at once can't take the same one.
-- Every notice waiting for a person comes along with their first. A post's
-- words are read now, so an edit made while it waited is in the email.
create or replace function public.claim_notification_emails(p_limit int)
returns table (id uuid, user_id uuid, email text, full_name text, kind text,
               title text, body text, author text, discipline text,
               attachments jsonb, schedule_date date, schedule jsonb)
language plpgsql volatile security definer
set search_path = ''
as $$
#variable_conflict use_column
begin
  if not exists (select 1 from private.email_config c where c.mode <> 'off') then
    return;
  end if;

  update public.notification_emails e set status = 'skipped'
   where e.status = 'pending' and e.send_after <= now()
     and (not exists (select 1 from public.notification_email_audience() a
                       where a.user_id = e.user_id
                         and (e.kind <> 'post' or a.email_updates))
          or e.send_after < now() - interval '1 day'
          or (e.kind = 'schedule'
              and (e.schedule_date <= (now() at time zone 'America/Los_Angeles')::date
                   or not (exists (select 1 from public.registrations r where r.user_id = e.user_id)
                           or exists (select 1 from public.session_volunteers v where v.user_id = e.user_id)))));

  return query
  with due as (
    select e.id, e.user_id, e.kind from public.notification_emails e
     where e.status = 'pending' and e.send_after <= now()
     order by e.send_after, e.user_id
     limit p_limit
     for update skip locked
  ),
  claimed as (
    update public.notification_emails e
       set status = 'sending', claimed_at = now(), error = null
     where e.status = 'pending'
       and (e.id in (select d.id from due d)
            or (e.kind = 'notice'
                and e.user_id in (select d.user_id from due d where d.kind = 'notice')))
    returning e.*
  )
  select c.id, c.user_id, a.email, a.full_name, c.kind,
         case c.kind when 'post' then n.title else c.title end,
         case c.kind when 'post' then n.body else c.body end,
         n.author,
         case when n.discipline_id is null then null
              else coalesce(d.name, n.audience) end,
         case c.kind when 'post' then n.attachments end,
         c.schedule_date,
         case c.kind when 'schedule' then (
           select jsonb_agg(jsonb_build_object(
                    'title', s.title, 'start', s.start_time, 'end', s.end_time,
                    'room', nullif(btrim(s.room), ''), 'as', t.how)
                    order by s.start_time::time, s.title)
             from (select distinct on (x.session_id) x.session_id, x.how
                     from (select v.session_id, 'manager' as how, 0 as rank
                             from public.session_volunteers v where v.user_id = c.user_id
                           union all
                           select r.session_id, r.participation_type, 1
                             from public.registrations r where r.user_id = c.user_id) x
                    order by x.session_id, x.rank) t
             join public.sessions s on s.id = t.session_id) end
    from claimed c
    join public.notification_email_audience() a on a.user_id = c.user_id
    left join public.announcements n on n.id = c.announcement_id
    left join public.disciplines d on d.id = n.discipline_id
   order by c.created_at, c.id;
end;
$$;

-- Records what happened to claimed emails. p_resend_ids lines up with p_ids,
-- or is null when nothing was accepted.
create or replace function public.record_notification_emails(
  p_ids uuid[], p_status text, p_resend_ids text[], p_error text)
returns void
language sql volatile security definer
set search_path = ''
as $$
  update public.notification_emails e
     set status = p_status,
         resend_id = p_resend_ids[array_position(p_ids, e.id)],
         error = p_error,
         sent_at = case when p_status = 'sent' then now() end
   where e.id = any (p_ids) and e.status = 'sending';
$$;

revoke all on function public.notification_email_audience() from public, anon, authenticated;
revoke all on function public.claim_notification_emails(int) from public, anon, authenticated;
revoke all on function public.record_notification_emails(uuid[], text, text[], text) from public, anon, authenticated;
grant execute on function public.notification_email_audience() to service_role;
grant execute on function public.claim_notification_emails(int) to service_role;
grant execute on function public.record_notification_emails(uuid[], text, text[], text) to service_role;

-- 4. Cron ----------------------------------------------------------------------
create or replace function private.flush_notification_emails()
returns void
language plpgsql security definer
set search_path = ''
as $$
declare
  cfg private.push_config%rowtype;
begin
  if not exists (select 1 from private.email_config c where c.mode <> 'off') then
    return;
  end if;
  perform private.queue_schedule_emails();
  if not exists (select 1 from public.notification_emails e
                  where e.status = 'pending' and e.send_after <= now()) then
    return;
  end if;
  select * into cfg from private.push_config where id;
  if not found then return; end if;
  perform net.http_post(
    url := replace(cfg.function_url, '/send-push', '/notification-email'),
    headers := jsonb_build_object('Content-Type', 'application/json',
                                  'x-push-secret', cfg.secret),
    body := '{}'::jsonb,
    timeout_milliseconds := 120000
  );
end;
$$;
revoke all on function private.flush_notification_emails() from public, anon, authenticated;

select cron.unschedule('notification-emails')
 where exists (select 1 from cron.job where jobname = 'notification-emails');
select cron.schedule('notification-emails', '* * * * *',
                     'select private.flush_notification_emails()');

-- Checks, any time:
--   select mode from private.email_config;
--   select kind, status, count(*) from public.notification_emails group by 1, 2;
