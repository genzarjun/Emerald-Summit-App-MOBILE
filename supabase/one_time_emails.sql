-- one_time_emails.sql: who gets each one-time email, and who already has.
-- Run on the live database Dec 22, 2026. Used by the one-time-email and
-- email-unsubscribe functions (see ONE_TIME_EMAILS.md). Additive
-- only: the Email updates switch, on for everyone, plus one table and three
-- functions that only the service role can use. Safe to re-run.
--
-- Campaigns:
--   pick-tracks  people with no tracks yet: not registered for any track
--                (participant, spectator or expert) and not managing one.
--                Participants, spectators and experts, plus anyone who
--                confirmed their email but never finished signing up.
--                Volunteers and admins are left out once they've finished
--                signing up: organizers give volunteers their tracks.
--   app-launch   everyone who finished signing up.
-- Both leave out anyone with Email updates off, test_accounts, addresses never confirmed with a sign-in,
-- and banned or deleted accounts.

-- The Email updates switch in Profile, on the website and in the app. The
-- unsubscribe link in an email turns it off (email-unsubscribe function).
-- Sign-in codes and bug-report copies don't look at it. People change their
-- own through the existing "Users update own profile" policy.
alter table public.profiles
  add column if not exists email_updates boolean not null default true;

create table if not exists public.one_time_emails (
  campaign   text not null,
  email      text not null,  -- lowercased
  user_id    uuid,           -- no foreign key: the record outlives the account
  status     text not null default 'sending'
             check (status in ('sending', 'sent', 'failed')),
  resend_id  text,
  error      text,
  claimed_at timestamptz not null default now(),
  sent_at    timestamptz,
  primary key (campaign, email)
);
-- sending: claimed; it may or may not have gone out
-- sent:    Resend accepted it (resend_id is its id in Resend's logs)
-- failed:  Resend turned it down; the next run tries it again
alter table public.one_time_emails enable row level security;
revoke all on public.one_time_emails from public, anon, authenticated;
grant select, insert, update, delete on public.one_time_emails to service_role;

-- Everyone a campaign is for right now, whether or not it was sent to them.
-- Security definer because it reads auth.users.
create or replace function public.one_time_email_audience(p_campaign text)
returns table (user_id uuid, email text, full_name text, role text, onboarded boolean)
language sql stable security definer
set search_path = ''
as $$
  select distinct on (lower(btrim(u.email)))
         u.id,
         lower(btrim(u.email)),
         coalesce(nullif(btrim(p.full_name), ''),
                  nullif(btrim(u.raw_user_meta_data ->> 'full_name'), ''),
                  nullif(btrim(u.raw_user_meta_data ->> 'name'), '')),
         p.role,
         p.onboarded
    from auth.users u
    join public.profiles p on p.id = u.id
   where btrim(coalesce(u.email, '')) <> ''
     and p.email_updates
     and u.email_confirmed_at is not null
     and u.deleted_at is null
     and (u.banned_until is null or u.banned_until < now())
     and not exists (select 1 from public.test_accounts t
                      where lower(btrim(t.email)) = lower(btrim(u.email)))
     and case p_campaign
           when 'pick-tracks' then
             (not p.onboarded or p.role in ('participant', 'parentSpectator', 'expert'))
             and not exists (select 1 from public.registrations r where r.user_id = u.id)
             and not exists (select 1 from public.session_volunteers v where v.user_id = u.id)
           when 'app-launch' then p.onboarded
           else false
         end
   order by lower(btrim(u.email)), u.created_at;
$$;

-- Claims the next person for a campaign and returns them, or nothing when
-- everyone is done. Who qualifies is checked again here, so someone who
-- picked a track a minute ago is skipped. The insert is the claim: a second
-- run at the same time can't get the same address. Someone who failed before
-- p_run_started is tried again; someone who failed during this run isn't.
-- With p_only (lowercased addresses), nobody outside that list is claimed.
create or replace function public.claim_one_time_email(p_campaign text, p_run_started timestamptz, p_only text[] default null)
returns table (user_id uuid, email text, full_name text, role text, onboarded boolean)
language sql volatile security definer
set search_path = ''
as $$
  with next as (
    select a.* from public.one_time_email_audience(p_campaign) a
     where (p_only is null or a.email = any (p_only))
       and not exists (
       select 1 from public.one_time_emails e
        where e.campaign = p_campaign and e.email = a.email
          and not (e.status = 'failed' and e.claimed_at < p_run_started))
     order by a.email
     limit 1
  ),
  claimed as (
    insert into public.one_time_emails as e (campaign, email, user_id)
    select p_campaign, n.email, n.user_id from next n
    on conflict (campaign, email) do update
       set status = 'sending', user_id = excluded.user_id, error = null, claimed_at = now()
     where e.status = 'failed' and e.claimed_at < p_run_started
    returning e.email
  )
  select n.* from next n join claimed c on c.email = n.email;
$$;

-- An email's unsubscribe link: turns Email updates off for one account. The
-- service role can read profiles but not write to it, so this is the one
-- write email-unsubscribe gets, and it can't turn anything on or change
-- anything else.
create or replace function public.turn_off_email_updates(p_user_id uuid)
returns void
language sql volatile security definer
set search_path = ''
as $$
  update public.profiles set email_updates = false
   where id = p_user_id and email_updates;
$$;

revoke all on function public.turn_off_email_updates(uuid) from public, anon, authenticated;
grant execute on function public.turn_off_email_updates(uuid) to service_role;
revoke all on function public.one_time_email_audience(text) from public, anon, authenticated;
revoke all on function public.claim_one_time_email(text, timestamptz, text[]) from public, anon, authenticated;
grant execute on function public.one_time_email_audience(text) to service_role;
grant execute on function public.claim_one_time_email(text, timestamptz, text[]) to service_role;

-- Checks, any time:
--   select role, onboarded, count(*) from public.one_time_email_audience('pick-tracks') group by 1, 2;
--   select campaign, status, count(*) from public.one_time_emails group by 1, 2;
