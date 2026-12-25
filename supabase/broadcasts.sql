-- broadcasts.sql: notifications an admin sends to everyone from the app
-- (Profile -> Send a notification). Run AFTER one_time_emails.sql (the Email
-- updates switch) and push_switch.sql (private.fill_name). Used by
-- the `broadcast` function; only the service role can call anything here.
-- Additive, safe to re-run.
--
-- Who gets the email: every account with a confirmed address, finished
-- signing up or not. Left out: anyone with Email updates off, test accounts,
-- and banned or deleted accounts.
-- Who gets the push: everyone who finished signing up, as a bell note that
-- the push trigger sends on. The function refuses pushes until the
-- BROADCAST_PUSH secret is "on".

create table if not exists public.broadcasts (
  id          uuid primary key,  -- made by the app, so a retry can't send twice
  created_by  uuid,              -- no foreign key: the record outlives the account
  sender_name text,
  created_at  timestamptz not null default now(),
  subject     text,              -- null when there is no email
  html        text,
  push_title  text,              -- null when there is no push
  push_body   text,
  push_count  int
);

create table if not exists public.broadcast_emails (
  broadcast_id uuid not null references public.broadcasts (id) on delete cascade,
  email        text not null,  -- lowercased
  user_id      uuid not null,
  full_name    text,
  status       text not null default 'pending'
               check (status in ('pending', 'sending', 'sent', 'failed', 'skipped')),
  resend_id    text,
  error        text,
  claimed_at   timestamptz,
  sent_at      timestamptz,
  primary key (broadcast_id, email)
);
-- pending: not sent yet; "Finish sending" picks these up
-- sending: handed to Resend with no clear answer, so it may have gone out.
--          Never retried on its own.
-- sent:    Resend accepted it
-- failed:  Resend refused this one address or email
-- skipped: turned Email updates off (or left) before their turn

alter table public.broadcasts enable row level security;
alter table public.broadcast_emails enable row level security;
revoke all on public.broadcasts, public.broadcast_emails from public, anon, authenticated;
grant select on public.broadcasts, public.broadcast_emails to service_role;

-- Security definer because it reads auth.users.
create or replace function public.broadcast_audience()
returns table (user_id uuid, email text, full_name text)
language sql stable security definer
set search_path = ''
as $$
  select distinct on (lower(btrim(u.email)))
         u.id,
         lower(btrim(u.email)),
         coalesce(nullif(btrim(p.full_name), ''),
                  nullif(btrim(u.raw_user_meta_data ->> 'full_name'), ''),
                  nullif(btrim(u.raw_user_meta_data ->> 'name'), ''))
    from auth.users u
    join public.profiles p on p.id = u.id
   where btrim(coalesce(u.email, '')) <> ''
     and p.email_updates
     and u.email_confirmed_at is not null
     and u.deleted_at is null
     and (u.banned_until is null or u.banned_until < now())
     and not exists (select 1 from public.test_accounts t
                      where lower(btrim(t.email)) = lower(btrim(u.email)))
   order by lower(btrim(u.email)), u.created_at;
$$;

-- How many people a push from this page reaches: [phones] on their phone, and
-- [bell] in the app's bell.
create or replace function public.broadcast_push_reach()
returns json
language sql stable security definer
set search_path = ''
as $$
  select json_build_object(
           'phones', count(*) filter (where p.id in (select a.user_id from public.push_audience() a)),
           'bell', count(*))
    from public.profiles p
   where p.onboarded;
$$;

-- Saves a broadcast with its list of people, and writes the bell notes for a
-- push. The same id again does nothing, unless the content is different.
create or replace function public.start_broadcast(
  p_id uuid, p_user_id uuid, p_sender_name text,
  p_subject text, p_html text, p_push_title text, p_push_body text)
returns void
language plpgsql volatile security definer
set search_path = ''
as $$
declare
  v_count int;
begin
  insert into public.broadcasts (id, created_by, sender_name, subject, html, push_title, push_body)
  values (p_id, p_user_id, p_sender_name, p_subject, p_html, p_push_title, p_push_body)
  on conflict (id) do nothing;
  if not found then
    if not exists (
      select 1 from public.broadcasts b
       where b.id = p_id
         and (b.subject, b.html, b.push_title, b.push_body)
             is not distinct from (p_subject, p_html, p_push_title, p_push_body)) then
      raise exception 'already_started';
    end if;
    return;
  end if;

  if p_html is not null then
    insert into public.broadcast_emails (broadcast_id, email, user_id, full_name)
    select p_id, a.email, a.user_id, a.full_name from public.broadcast_audience() a;
  end if;

  if p_push_title is not null then
    insert into public.notifications (user_id, kind, title, body)
    select p.id, 'notice',
           private.fill_name(p_push_title, p.full_name),
           private.fill_name(p_push_body, p.full_name)
      from public.profiles p
     where p.onboarded;
    -- The people whose phones get it, not everyone with the bell note.
    v_count := (public.broadcast_push_reach() ->> 'phones')::int;
    update public.broadcasts set push_count = v_count where id = p_id;
  end if;
end;
$$;

-- Claims the next emails to send. Two runs at once can't claim the same one.
-- Anyone who switched Email updates off since the start is skipped.
create or replace function public.claim_broadcast_emails(p_id uuid, p_limit int)
returns table (user_id uuid, email text, full_name text)
language plpgsql volatile security definer
set search_path = ''
as $$
begin
  update public.broadcast_emails e set status = 'skipped'
   where e.broadcast_id = p_id and e.status = 'pending'
     and not exists (select 1 from public.broadcast_audience() a where a.email = e.email);

  return query
  with next as (
    select e.email from public.broadcast_emails e
     where e.broadcast_id = p_id and e.status = 'pending'
     order by e.email
     limit p_limit
     for update skip locked
  )
  update public.broadcast_emails e
     set status = 'sending', claimed_at = now(), error = null
    from next n
   where e.broadcast_id = p_id and e.email = n.email
  returning e.user_id, e.email, e.full_name;
end;
$$;

-- Records what happened to claimed emails. p_resend_ids lines up with
-- p_emails, or is null when nothing was accepted.
create or replace function public.record_broadcast_emails(
  p_id uuid, p_emails text[], p_status text, p_resend_ids text[], p_error text)
returns void
language sql volatile security definer
set search_path = ''
as $$
  update public.broadcast_emails e
     set status = p_status,
         resend_id = p_resend_ids[array_position(p_emails, e.email)],
         error = p_error,
         sent_at = case when p_status = 'sent' then now() end
   where e.broadcast_id = p_id and e.email = any (p_emails) and e.status = 'sending';
$$;

-- The app's "Sent" list, newest first; or one broadcast.
create or replace function public.broadcast_history(p_id uuid default null)
returns table (id uuid, created_at timestamptz, sender_name text, subject text,
               push_title text, push_count int, sent bigint, waiting bigint,
               unsure bigint, failed bigint, skipped bigint)
language sql stable security definer
set search_path = ''
as $$
  select b.id, b.created_at, b.sender_name, b.subject, b.push_title, b.push_count,
         count(*) filter (where e.status = 'sent'),
         count(*) filter (where e.status = 'pending'),
         count(*) filter (where e.status = 'sending'),
         count(*) filter (where e.status = 'failed'),
         count(*) filter (where e.status = 'skipped')
    from public.broadcasts b
    left join public.broadcast_emails e on e.broadcast_id = b.id
   where p_id is null or b.id = p_id
   group by b.id
   order by b.created_at desc
   limit 20;
$$;

revoke all on function public.broadcast_push_reach() from public, anon, authenticated;
revoke all on function public.broadcast_audience() from public, anon, authenticated;
revoke all on function public.start_broadcast(uuid, uuid, text, text, text, text, text) from public, anon, authenticated;
revoke all on function public.claim_broadcast_emails(uuid, int) from public, anon, authenticated;
revoke all on function public.record_broadcast_emails(uuid, text[], text, text[], text) from public, anon, authenticated;
revoke all on function public.broadcast_history(uuid) from public, anon, authenticated;
grant execute on function public.broadcast_push_reach() to service_role;
grant execute on function public.broadcast_audience() to service_role;
grant execute on function public.start_broadcast(uuid, uuid, text, text, text, text, text) to service_role;
grant execute on function public.claim_broadcast_emails(uuid, int) to service_role;
grant execute on function public.record_broadcast_emails(uuid, text[], text, text[], text) to service_role;
grant execute on function public.broadcast_history(uuid) to service_role;
