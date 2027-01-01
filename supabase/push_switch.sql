-- Emerald Summit — the Push notifications switch, and names in messages
-- Run AFTER push_notifications.sql. Needs pg_net. Safe to re-run.
--
--  1. The switch in Profile is `profiles.notifications_enabled` (default on).
--     Off: no pushes to that account's phones. The bell doesn't change.
--     public.push_audience() is who can get one, for the push itself and the
--     counts shown before sending.
--  2. private.fill_name(): {first name} / {name} for one person, used by
--     broadcasts.sql (Send a notification).
-- Each push, sent or not, is written to notification_log (notification_log.sql).

-- 1. Who can get a push, and the push trigger ------------------------------------
-- Accounts with the app on a phone and the switch on. The phone's own settings
-- can still block it; the server can't see those.
create or replace function public.push_audience()
returns table (user_id uuid)
language sql stable security definer
set search_path = ''
as $$
  select p.id
    from public.profiles p
   where p.notifications_enabled is distinct from false
     and exists (select 1 from public.device_tokens t where t.user_id = p.id)
     and exists (select 1 from private.push_config c where c.enabled);
$$;
revoke all on function public.push_audience() from public, anon, authenticated;
grant execute on function public.push_audience() to service_role;

create or replace function private.push_new_notifications()
returns trigger
language plpgsql security definer set search_path = private, public as $$
declare
  cfg       private.push_config%rowtype;
  v_rows    jsonb := '[]';
  -- The rolling admin notice that pushes at most once per admin per 30 minutes.
  v_limited constant text := 'Problem with the Google Sheet';
  -- Notes about a teammate at an exhibit: up to 6 pushes per person in 10
  -- minutes. Adding and removing a track over and over makes a new one each
  -- time, and the bell always has the latest.
  v_away    constant text[] := array['A teammate will be away', 'A teammate is free again'];
begin
  select * into cfg from private.push_config where id;
  -- With pushes paused nobody is in push_audience(), so v_rows stays empty.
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
   where n.user_id in (select a.user_id from public.push_audience() a)
     and not (n.kind = 'notice' and n.title = v_limited and exists (
           select 1 from private.push_cooldowns c
            where c.user_id = n.user_id and c.key = n.title
              and c.sent_at > now() - interval '30 minutes'))
     and not (n.title = any (v_away) and (
           select count(*) from public.notification_log l
            where l.user_id = n.user_id and l.channel = 'push'
              and l.status <> 'skipped' and l.title = any (v_away)
              and l.at > now() - interval '10 minutes') >= 6);

  begin
    perform private.log_pushes(
      (select array_agg(n.id) from new_rows n),
      (select array_agg((r ->> 'id')::uuid) from jsonb_array_elements(v_rows) r));
  exception when others then
    raise warning 'log_pushes failed: %', sqlerrm;
  end;

  if jsonb_array_length(v_rows) = 0 then
    return null;
  end if;

  insert into private.push_cooldowns (user_id, key, sent_at)
  select (r ->> 'user_id')::uuid, r ->> 'title', now()
    from jsonb_array_elements(v_rows) r
   where r ->> 'kind' = 'notice' and r ->> 'title' = v_limited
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

-- 2. Names -----------------------------------------------------------------------
-- {first name} and {name} in a message, for one person. With no name on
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
