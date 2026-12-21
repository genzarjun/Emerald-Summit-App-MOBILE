-- Emerald Summit — the Push notifications switch, and pushes you write in a
-- Google Sheet
-- Run AFTER push_notifications.sql. Needs pg_net and pg_cron. Safe to re-run.
--
--  1. The switch in Profile is `profiles.notifications_enabled` (default on).
--     Off: no pushes to that account's phones. The bell doesn't change.
--  2. "Problem with the push sheet" (the admins' notice about a bad row) gets
--     the same 30-minute limit as the Google Sheet notice.
--  3. send_sheet_push(): the push-sheet function calls it for each row whose
--     time has come. It writes one bell note per person in the audience, with
--     {first name} / {name} filled in, and the push trigger sends them. Each
--     time + audience sends once (public.sheet_pushes), so fixing a typo
--     after it went out doesn't send it again.
--  4. A cron job calls push-sheet every 5 minutes, with the same secret as
--     send-push (private.push_config).
--
-- After running this file:
--   supabase secrets set PUSH_SHEET_ID=<the sheet's id, from its link>
--   supabase functions deploy push-sheet --no-verify-jwt

-- 1 + 2. The push trigger, now skipping switched-off accounts ---------------------
create or replace function private.push_new_notifications()
returns trigger
language plpgsql security definer set search_path = private, public as $$
declare
  cfg       private.push_config%rowtype;
  v_rows    jsonb;
  -- Rolling admin notices that push at most once per admin per 30 minutes.
  v_limited constant text[] := array['Problem with the Google Sheet',
                                     'Problem with the push sheet'];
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
     and not exists (select 1 from public.profiles p
                      where p.id = n.user_id and p.notifications_enabled = false)
     and not (n.kind = 'notice' and n.title = any (v_limited) and exists (
           select 1 from private.push_cooldowns c
            where c.user_id = n.user_id and c.key = n.title
              and c.sent_at > now() - interval '30 minutes'));

  if jsonb_array_length(v_rows) = 0 then
    return null;
  end if;

  insert into private.push_cooldowns (user_id, key, sent_at)
  select (r ->> 'user_id')::uuid, r ->> 'title', now()
    from jsonb_array_elements(v_rows) r
   where r ->> 'kind' = 'notice' and r ->> 'title' = any (v_limited)
  on conflict (user_id, key) do update set sent_at = excluded.sent_at;

  perform net.http_post(
    url := cfg.function_url,
    headers := jsonb_build_object('Content-Type', 'application/json',
                                  'x-push-secret', cfg.secret),
    body := jsonb_build_object('notifications', v_rows),
    timeout_milliseconds := 30000
  );
  return null;
exception
  when others then
    raise warning 'push_new_notifications failed: %', sqlerrm;
    return null;
end;
$$;

-- Step 84 keyed the Google Sheet limit as 'sheet_notice'; it's the title now.
delete from private.push_cooldowns where key = 'sheet_notice';

-- 3. Pushes from the sheet -------------------------------------------------------
create table if not exists public.sheet_pushes (
  key         text primary key,
  send_at     timestamptz not null,
  audience    text not null,
  title       text not null,
  body        text not null,
  recipients  int not null default 0,
  sent_at     timestamptz not null default now()
);
alter table public.sheet_pushes enable row level security;
revoke all on public.sheet_pushes from public, anon, authenticated;
grant select, insert, update, delete on public.sheet_pushes to service_role;

-- {first name} and {name} in a sheet message, for one person. With no name on
-- file the placeholder goes, along with the space before it ("in 3 days
-- {first name}!!" → "in 3 days!!").
create or replace function private.fill_name(p_text text, p_full_name text)
returns text
language plpgsql immutable as $$
declare
  v_full  text := coalesce(btrim(p_full_name), '');
  v_first text := split_part(v_full, ' ', 1);
  v_out   text := p_text;
begin
  if v_full = '' then
    v_out := regexp_replace(v_out, '\s*\{\s*(first\s*)?name\s*\}', '', 'gi');
    return btrim(v_out);
  end if;
  v_out := regexp_replace(v_out, '\{\s*first\s*name\s*\}', v_first, 'gi');
  v_out := regexp_replace(v_out, '\{\s*name\s*\}', v_full, 'gi');
  return v_out;
end;
$$;

-- Sends one sheet row: a bell note for each onboarded person it reaches
-- (everyone, or anyone with one of p_roles, or anyone in one of
-- p_disciplines: registered in one of its sessions, or a volunteer managing
-- it). Returns how many people, or null if this key already went out.
create or replace function public.send_sheet_push(
  p_key         text,
  p_send_at     timestamptz,
  p_audience    text,
  p_everyone    boolean,
  p_roles       text[],
  p_disciplines text[],
  p_title       text,
  p_body        text)
returns int
language plpgsql security definer set search_path = public, private as $$
declare
  v_count int;
begin
  insert into public.sheet_pushes (key, send_at, audience, title, body)
  values (p_key, p_send_at, p_audience, p_title, p_body)
  on conflict (key) do nothing;
  if not found then
    return null;
  end if;

  insert into public.notifications (user_id, kind, title, body)
  select p.id, 'notice',
         private.fill_name(p_title, p.full_name),
         private.fill_name(p_body, p.full_name)
    from public.profiles p
   where p.onboarded
     and (
       p_everyone
       or p.role = any (coalesce(p_roles, '{}'))
       or (cardinality(coalesce(p_disciplines, '{}')) > 0
           and p.role = 'volunteer' and p.can_edit_sessions
           and (p.managed_disciplines @> array['*']
                or p.managed_disciplines && coalesce(p_disciplines, '{}')))
       or exists (
         select 1
           from public.registrations r
           join public.sessions s on s.id = r.session_id
          where r.user_id = p.id
            and s.discipline_id = any (coalesce(p_disciplines, '{}')))
     );
  get diagnostics v_count = row_count;

  update public.sheet_pushes set recipients = v_count where key = p_key;
  return v_count;
end;
$$;

revoke all on function public.send_sheet_push(text, timestamptz, text, boolean, text[], text[], text, text)
  from public, anon, authenticated;
grant execute on function public.send_sheet_push(text, timestamptz, text, boolean, text[], text[], text, text)
  to service_role;

-- 4. Cron ------------------------------------------------------------------------
create or replace function private.flush_push_sheet()
returns void language plpgsql security definer set search_path = private, public as $$
declare
  cfg private.push_config%rowtype;
begin
  select * into cfg from private.push_config where id;
  if not found or not cfg.enabled then return; end if;
  perform net.http_post(
    url := replace(cfg.function_url, '/send-push', '/push-sheet'),
    headers := jsonb_build_object('Content-Type', 'application/json',
                                  'x-push-secret', cfg.secret),
    body := '{}'::jsonb,
    timeout_milliseconds := 30000
  );
end;
$$;
revoke all on function private.flush_push_sheet() from public, anon, authenticated;

select cron.unschedule('push-sheet')
 where exists (select 1 from cron.job where jobname = 'push-sheet');
select cron.schedule('push-sheet', '*/5 * * * *', 'select private.flush_push_sheet()');
