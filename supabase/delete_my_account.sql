-- delete_my_account(p_future_programs): lets a signed-in person delete their
-- own account, and tells EAF. Used by Profile > Delete account in the app
-- (lib/widgets/delete_account_dialog.dart) and on the website
-- (src/services/auth.ts). Needs pg_net, pg_cron and private.push_config
-- (push_notifications.sql). Safe to re-run.
--
-- It deletes the caller's auth.users row, and only ever the caller's
-- (auth.uid()); there is no parameter to point it at someone else.
-- What happens to their data is up to the foreign keys: tables that
-- reference auth.users / profiles with ON DELETE CASCADE lose their rows,
-- SET NULL ones keep the row without the person. If any reference has no
-- ON DELETE rule, the whole delete fails and nothing changes (the screens
-- say "Couldn't delete your account").
--
-- EAF's contact list is in Google Workspace, where the database can't reach
-- it, so EAF gets an email for every deleted account:
--   p_future_programs true   they ticked "I'm interested in future EAF
--                            programs": keep them on the list.
--   false or left out        take them off within 30 days, as the privacy
--                            policy promises. Older versions of the app never
--                            send it, so they count as not ticked.
-- Test accounts send none. An account deleted from the Supabase dashboard
-- doesn't go through here either, so EAF has to be told by hand.
--
-- The email waits in deleted_account_emails and its row is removed as soon as
-- Resend accepts it, so nothing about the person stays in the database. A
-- cron job calls the deleted-account-email function every 5 minutes while
-- anything is waiting, so one that fails is tried again:
--   supabase functions deploy deleted-account-email --no-verify-jwt --use-api

create table if not exists public.deleted_account_emails (
  id              uuid primary key default gen_random_uuid(),
  full_name       text,
  email           text not null,
  phone           text, -- only when they asked to be kept
  role            text,
  future_programs boolean not null,
  deleted_at      timestamptz not null default now()
);
-- No reference to auth.users: the row has to outlive the account.
alter table public.deleted_account_emails enable row level security;
revoke all on public.deleted_account_emails from public, anon, authenticated;
grant select, delete on public.deleted_account_emails to service_role;

-- The version with no parameter has to go, or a call that leaves the
-- parameter out would match both.
drop function if exists public.delete_my_account();

create or replace function public.delete_my_account(p_future_programs boolean default false)
returns void
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  uid    uuid := auth.uid();
  v_keep boolean := coalesce(p_future_programs, false);
begin
  if uid is null then
    raise exception 'not_signed_in';
  end if;

  insert into public.deleted_account_emails (full_name, email, phone, role, future_programs)
  select nullif(btrim(p.full_name), ''),
         btrim(u.email),
         case when v_keep then nullif(btrim(p.details ->> 'phone'), '') end,
         p.role,
         v_keep
    from auth.users u
    left join public.profiles p on p.id = u.id
   where u.id = uid
     and btrim(coalesce(u.email, '')) <> ''
     and not exists (select 1 from public.test_accounts t
                      where lower(btrim(t.email)) = lower(btrim(u.email)));

  -- Two send records have no foreign key to the account, so they are cleared
  -- here.
  delete from public.broadcast_emails where user_id = uid;
  delete from public.one_time_emails where user_id = uid;

  delete from auth.users where id = uid;
end;
$$;

revoke all on function public.delete_my_account(boolean) from public, anon;
grant execute on function public.delete_my_account(boolean) to authenticated;

create or replace function private.flush_deleted_account_emails()
returns void
language plpgsql security definer
set search_path = ''
as $$
declare
  cfg private.push_config%rowtype;
begin
  if not exists (select 1 from public.deleted_account_emails) then
    return;
  end if;
  select * into cfg from private.push_config where id;
  if not found then return; end if;
  perform net.http_post(
    url := replace(cfg.function_url, '/send-push', '/deleted-account-email'),
    headers := jsonb_build_object('Content-Type', 'application/json',
                                  'x-push-secret', cfg.secret),
    body := '{}'::jsonb,
    timeout_milliseconds := 60000
  );
end;
$$;
revoke all on function private.flush_deleted_account_emails() from public, anon, authenticated;

select cron.unschedule('deleted-account-emails')
 where exists (select 1 from cron.job where jobname = 'deleted-account-emails');
select cron.schedule('deleted-account-emails', '*/5 * * * *',
                     'select private.flush_deleted_account_emails()');

notify pgrst, 'reload schema';

-- Check, any time. Rows older than a few minutes mean EAF isn't being told:
--   select count(*), min(deleted_at) from public.deleted_account_emails;
