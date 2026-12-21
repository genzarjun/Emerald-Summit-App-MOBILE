-- Emerald Summit — push notifications (iPhone and Android, through Firebase)
-- Run AFTER notifications_setup.sql and allowlist_sync_secret.sql (it reuses
-- the `private` schema). Needs pg_net. Safe to re-run.
--
-- Every new note in the bell (`notifications`) is also sent as a push to the
-- person's phones: new posts that reach them, personal notices and session
-- reminders. One webhook covers them all, since the bell's rows already have
-- the audience worked out.
--
--  1. public.device_tokens: one row per phone, written only through
--     register_device_token() on sign-in and unregister_device_token() on
--     sign-out. Nobody reads it but the send-push function (service role).
--  2. private.push_config holds the function URL and a shared secret,
--     generated here so it never sits in git.
--  3. After each insert into notifications, one call to send-push carries all
--     the new rows (a post to everyone is one call, not one per person).
--     Rows for people with no phone saved are left out.
--  4. "Problem with the Google Sheet": at most one push per admin per 30
--     minutes, so a sheet that breaks, gets fixed and breaks again while
--     someone is editing it doesn't buzz every 5 minutes. A changed problem
--     updates the bell note in place and sends no push (no insert).
--
-- One-time setup after running this file:
--   select secret from private.push_config;
--   supabase secrets set PUSH_WEBHOOK_SECRET=<that value>
--   supabase secrets set FCM_SERVICE_ACCOUNT="$(cat <service-account>.json)"
--   supabase functions deploy send-push --no-verify-jwt
-- Until the function is deployed, the calls fail quietly and nothing else
-- changes. To pause pushes: update private.push_config set enabled = false;

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

-- 1. Device tokens -----------------------------------------------------------
create table if not exists public.device_tokens (
  token       text primary key,
  user_id     uuid not null references auth.users (id) on delete cascade,
  platform    text not null check (platform in ('ios', 'android')),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create index if not exists device_tokens_user_idx
  on public.device_tokens (user_id);

-- No policies: apps go through the functions below.
alter table public.device_tokens enable row level security;
revoke all on public.device_tokens from public, anon, authenticated;
grant select, insert, update, delete on public.device_tokens to service_role;

-- Saves this phone's token for the signed-in account. A phone that someone
-- else used before moves to the new account. At most 10 phones per account;
-- the oldest goes first.
create or replace function public.register_device_token(p_token text, p_platform text)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then
    raise exception 'not_signed_in';
  end if;
  if p_token is null or length(p_token) < 20 or length(p_token) > 4096 then
    raise exception 'bad_token';
  end if;
  if p_platform is null or p_platform not in ('ios', 'android') then
    raise exception 'bad_platform';
  end if;

  insert into public.device_tokens (token, user_id, platform)
  values (p_token, v_user, p_platform)
  on conflict (token) do update
    set user_id = excluded.user_id,
        platform = excluded.platform,
        updated_at = now();

  delete from public.device_tokens
   where user_id = v_user
     and token in (select token from public.device_tokens
                    where user_id = v_user
                    order by updated_at desc
                    offset 10);
end;
$$;

-- Removes this phone's token from the signed-in account (sign-out).
create or replace function public.unregister_device_token(p_token text)
returns void
language sql security definer set search_path = public as $$
  delete from public.device_tokens
   where token = p_token and user_id = auth.uid();
$$;

revoke all on function public.register_device_token(text, text) from public, anon;
revoke all on function public.unregister_device_token(text) from public, anon;
grant execute on function public.register_device_token(text, text) to authenticated;
grant execute on function public.unregister_device_token(text) to authenticated;

-- 2. Config row ---------------------------------------------------------------
create table if not exists private.push_config (
  id           boolean primary key default true check (id),
  function_url text not null,
  secret       text not null,
  enabled      boolean not null default true
);
alter table private.push_config enable row level security;

-- Re-running keeps the existing secret, so the function secret stays valid.
insert into private.push_config (id, function_url, secret)
values (true,
        'https://dgrskmykbkvphnaasfzl.supabase.co/functions/v1/send-push',
        encode(extensions.gen_random_bytes(32), 'hex'))
on conflict (id) do nothing;

-- When each admin last got a Google Sheet push.
create table if not exists private.push_cooldowns (
  user_id  uuid not null references auth.users (id) on delete cascade,
  key      text not null,
  sent_at  timestamptz not null,
  primary key (user_id, key)
);
alter table private.push_cooldowns enable row level security;

-- 3. The call -----------------------------------------------------------------
create or replace function private.push_new_notifications()
returns trigger
language plpgsql security definer set search_path = private, public as $$
declare
  cfg      private.push_config%rowtype;
  v_rows   jsonb;
  v_sheet  constant text := 'Problem with the Google Sheet';
begin
  select * into cfg from private.push_config where id;
  if not found or not cfg.enabled then
    return null;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', n.id,
           'user_id', n.user_id,
           'kind', n.kind,
           'title', n.title,
           'body', left(n.body, 1000),
           'announcement_id', n.announcement_id,
           'session_id', n.session_id)), '[]'::jsonb)
    into v_rows
    from new_rows n
   where exists (select 1 from public.device_tokens t where t.user_id = n.user_id)
     and not (n.kind = 'notice' and n.title = v_sheet and exists (
           select 1 from private.push_cooldowns c
            where c.user_id = n.user_id and c.key = 'sheet_notice'
              and c.sent_at > now() - interval '30 minutes'));

  if jsonb_array_length(v_rows) = 0 then
    return null;
  end if;

  insert into private.push_cooldowns (user_id, key, sent_at)
  select (r ->> 'user_id')::uuid, 'sheet_notice', now()
    from jsonb_array_elements(v_rows) r
   where r ->> 'kind' = 'notice' and r ->> 'title' = v_sheet
  on conflict (user_id, key) do update set sent_at = excluded.sent_at;

  -- pg_net sends after the transaction commits, so a rolled-back insert
  -- sends nothing.
  perform net.http_post(
    url := cfg.function_url,
    headers := jsonb_build_object('Content-Type', 'application/json',
                                  'x-push-secret', cfg.secret),
    body := jsonb_build_object('notifications', v_rows),
    timeout_milliseconds := 30000
  );
  return null;
exception
  -- A push problem never blocks the note itself.
  when others then
    raise warning 'push_new_notifications failed: %', sqlerrm;
    return null;
end;
$$;

revoke all on function private.push_new_notifications() from public;

drop trigger if exists push_new_notifications on public.notifications;
create trigger push_new_notifications
  after insert on public.notifications
  referencing new table as new_rows
  for each statement execute function private.push_new_notifications();
