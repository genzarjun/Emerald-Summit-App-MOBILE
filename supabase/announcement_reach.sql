-- Emerald Summit: how many people an announcement will reach
-- Run AFTER notification_emails.sql. Safe to re-run. Changes nothing: it only
-- counts, for the review page the app and website show before a post goes out (they ask
-- through the announcement-email function).
--
-- The rules must stay the same as the real send:
--   people: who gets a bell note, notify_from_announcement() in
--           notifications_setup.sql
--   phones: those of them who get a push, push_audience() in push_switch.sql
--   emails: those of them who can be emailed, notification_email_audience()
--           and the off/test/on switch in notification_emails.sql
-- Whoever posts gets neither, so they aren't counted. Only people who may post
-- to that audience can ask.

create or replace function public.announcement_reach(p_discipline_id text default null)
returns json
language plpgsql stable security definer
set search_path = ''
as $$
declare
  v_result json;
begin
  if not coalesce(case when p_discipline_id is null then public.is_admin()
                       else public.can_post_to_discipline(p_discipline_id) end, false) then
    raise exception 'not_allowed';
  end if;

  with reached as (
    select p.id
      from public.profiles p
     where p.id is distinct from auth.uid()
       and (
         p_discipline_id is null
         or p.role = 'admin'
         or (p.role = 'volunteer' and p.can_edit_sessions
             and (p.managed_disciplines @> array['*']
                  or p.managed_disciplines @> array[p_discipline_id]))
         or exists (
           select 1
             from public.registrations r
             join public.sessions s on s.id = r.session_id
            where r.user_id = p.id
              and s.discipline_id = p_discipline_id)
       )
  )
  select json_build_object(
           'people', (select count(*) from reached),
           'phones', (select count(*) from reached r
                       where r.id in (select a.user_id from public.push_audience() a)),
           'emails', (select count(*)
                        from reached r
                        join public.notification_email_audience() a on a.user_id = r.id
                       where exists (select 1 from private.email_config c
                                      where c.mode = 'on'
                                         or (c.mode = 'test' and r.id = any (c.test_users)))))
    into v_result;
  return v_result;
end;
$$;

revoke all on function public.announcement_reach(text) from public, anon;
grant execute on function public.announcement_reach(text) to authenticated;
