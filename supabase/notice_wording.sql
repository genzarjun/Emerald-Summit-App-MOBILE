-- Notice wording: the notices people get on their phone, in the bell and by
-- email say "track" and "organizer", like the app and the website. They still
-- said "session" and "admin" in places, and one had an em dash.
--
-- Run the whole file once in the Supabase SQL editor. It is one transaction and
-- safe to run again. It replaces 12 functions with the live ones from
-- Jan 1, 2027, with only the words in the notices changed. Notices already sent
-- keep their old words. SUPABASE.md step 104.

begin;

-- public.queue_session_reminders
CREATE OR REPLACE FUNCTION public.queue_session_reminders(p_user uuid DEFAULT NULL::uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_now   timestamp := now() at time zone 'America/Los_Angeles';
  v_day   date;
  v_count int;
begin
  select summit_date into v_day from public.summit_settings;
  if v_day is null or v_now::date <> v_day then
    return 0;
  end if;

  insert into public.notifications (user_id, kind, title, body, session_id)
  select people.user_id, 'reminder',
         'Coming up at ' || to_char(v_day + s.start_time::time, 'FMHH12:MI AM') || ': ' || s.title,
         'Your track starts within the hour.',
         s.id
    from public.sessions s
    join (
      select r.user_id, r.session_id from public.registrations r
      union
      select v.user_id, v.session_id from public.session_volunteers v
    ) people on people.session_id = s.id
   where v_day + s.start_time::time > v_now
     and v_day + s.start_time::time <= v_now + interval '1 hour'
     and (p_user is null or people.user_id = p_user)
  on conflict do nothing;
  get diagnostics v_count = row_count;
  return v_count;
end;
$function$;

-- public.assign_volunteer_to_session
CREATE OR REPLACE FUNCTION public.assign_volunteer_to_session(p_session_id uuid, p_user_id uuid, p_confirm_registered boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_sess  public.sessions%rowtype;
  v_clash text;
  v_disc  text;
begin
  if not public.is_admin() then
    raise exception 'Only admins may assign volunteers';
  end if;

  if exists (select 1 from public.session_volunteers
             where session_id = p_session_id and user_id = p_user_id) then
    return jsonb_build_object('outcome', 'assigned');
  end if;

  select * into v_sess from public.sessions where id = p_session_id;
  if not found then
    raise exception 'Session not found';
  end if;

  -- Signed up for this session: they remove it from their day before they
  -- can manage it. This replaces the old 'registered_confirm' step, which let
  -- an admin assign them anyway; p_confirm_registered is kept for older app
  -- builds and no longer does anything.
  if exists (select 1 from public.registrations
              where user_id = p_user_id and session_id = p_session_id) then
    return jsonb_build_object('outcome', 'conflict',
                              'conflicting_title', v_sess.title,
                              'conflict_kind', 'registered_this');
  end if;

  select s.title into v_clash
    from public.session_volunteers sv
    join public.sessions s on s.id = sv.session_id
   where sv.user_id = p_user_id and s.id <> p_session_id
     and v_sess.start_time::time < s.end_time::time
     and s.start_time::time     < v_sess.end_time::time
   limit 1;
  if v_clash is null then
    select s.title into v_clash
      from public.registrations r
      join public.sessions s on s.id = r.session_id
     where r.user_id = p_user_id and s.id <> p_session_id
       and v_sess.start_time::time < s.end_time::time
       and s.start_time::time     < v_sess.end_time::time
     limit 1;
  end if;
  if v_clash is not null then
    return jsonb_build_object('outcome', 'conflict', 'conflicting_title', v_clash);
  end if;

  insert into public.session_volunteers (session_id, user_id, assigned_by)
    values (p_session_id, p_user_id, auth.uid());

  select name into v_disc from public.disciplines where id = v_sess.discipline_id;
  insert into public.announcements
    (title, body, author, audience, pinned, discipline_id, created_by,
     target_user_id, session_id)
  values (
    'You''re managing a track',
    format('You have been assigned to manage "%s" in %s.',
           v_sess.title, coalesce(v_disc, 'the Summit')),
    'Summit Organizer', 'Personal', false,
    v_sess.discipline_id, auth.uid(), p_user_id, p_session_id);

  return jsonb_build_object('outcome', 'assigned');
end;
$function$;

-- public.assign_volunteer_overriding_conflict
CREATE OR REPLACE FUNCTION public.assign_volunteer_overriding_conflict(p_session_id uuid, p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_sess  public.sessions%rowtype;
  v_clash text;
  v_disc  text;
  v_self  boolean := p_user_id = auth.uid();
begin
  if not public.is_admin() then
    raise exception 'Only admins may assign volunteers';
  end if;

  if exists (select 1 from public.session_volunteers
             where session_id = p_session_id and user_id = p_user_id) then
    return jsonb_build_object('outcome', 'assigned');
  end if;

  select * into v_sess from public.sessions where id = p_session_id;
  if not found then
    raise exception 'Session not found';
  end if;

  -- Signed up for this very session: still refused, override or not.
  if exists (select 1 from public.registrations
              where user_id = p_user_id and session_id = p_session_id) then
    return jsonb_build_object('outcome', 'conflict',
                              'conflicting_title', v_sess.title,
                              'conflict_kind', 'registered_this');
  end if;

  -- Find the clash being overridden (managed sessions first, then sign-ups),
  -- only to record it and name it in the notice.
  select s.title into v_clash
    from public.session_volunteers sv
    join public.sessions s on s.id = sv.session_id
   where sv.user_id = p_user_id and s.id <> p_session_id
     and v_sess.start_time::time < s.end_time::time
     and s.start_time::time     < v_sess.end_time::time
   limit 1;
  if v_clash is null then
    select s.title into v_clash
      from public.registrations r
      join public.sessions s on s.id = r.session_id
     where r.user_id = p_user_id and s.id <> p_session_id
       and v_sess.start_time::time < s.end_time::time
       and s.start_time::time     < v_sess.end_time::time
     limit 1;
  end if;

  insert into public.session_volunteers
    (session_id, user_id, assigned_by, conflict_override)
    values (p_session_id, p_user_id, auth.uid(), v_clash is not null);

  if not v_self then
    select name into v_disc from public.disciplines where id = v_sess.discipline_id;
    insert into public.announcements
      (title, body, author, audience, pinned, discipline_id, created_by,
       target_user_id, session_id)
    values (
      'You''re managing a track',
      format('You have been assigned to manage "%s" in %s.',
             v_sess.title, coalesce(v_disc, 'the Summit'))
        || case when v_clash is not null
             then format(' It overlaps with "%s", which is also on your schedule. '
                         'An organizer approved the overlap.', v_clash)
             else '' end,
      'Summit Organizer', 'Personal', false,
      v_sess.discipline_id, auth.uid(), p_user_id, p_session_id);
  end if;

  return jsonb_build_object('outcome', 'assigned',
                            'conflicting_title', v_clash);
end;
$function$;

-- public.assign_manager_replacing_conflicts
CREATE OR REPLACE FUNCTION public.assign_manager_replacing_conflicts(p_session_id uuid, p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_sess     public.sessions%rowtype;
  v_disc     text;
  v_replaced jsonb;
  v_item     jsonb;
  v_lines    text[] := '{}';
  v_self     boolean := p_user_id = auth.uid();
begin
  if not public.is_admin() then
    raise exception 'Only admins may assign volunteers';
  end if;

  if exists (select 1 from public.session_volunteers
             where session_id = p_session_id and user_id = p_user_id) then
    return jsonb_build_object('outcome', 'assigned', 'replaced', '[]'::jsonb);
  end if;

  select * into v_sess from public.sessions where id = p_session_id;
  if not found then
    raise exception 'Session not found';
  end if;

  v_replaced := public.manager_assignment_conflicts(p_session_id, p_user_id);

  for v_item in select * from jsonb_array_elements(v_replaced) loop
    if v_item->>'kind' = 'managing' then
      -- Their old "You're managing …" notice for it stays (a dated record).
      delete from public.session_volunteers
       where session_id = (v_item->>'session_id')::uuid and user_id = p_user_id;
      v_lines := v_lines || format('"%s" (you were managing it)', v_item->>'title');
    else
      -- Triggers hand off or delete the team and tell teammates.
      delete from public.registrations
       where session_id = (v_item->>'session_id')::uuid and user_id = p_user_id;
      if v_item->>'kind' = 'registered_this' then
        v_lines := v_lines || format('your sign-up to %s in "%s" (you''ll run it instead)',
          case v_item->>'participation_type'
            when 'expert' then 'serve as an expert'
            when 'spectator' then 'spectate'
            else 'participate' end,
          v_item->>'title');
      else
        v_lines := v_lines || format('"%s" (you were signed up to %s)',
          v_item->>'title',
          case v_item->>'participation_type'
            when 'expert' then 'serve as an expert'
            when 'spectator' then 'spectate'
            else 'participate' end);
      end if;
    end if;
  end loop;

  insert into public.session_volunteers (session_id, user_id, assigned_by)
    values (p_session_id, p_user_id, auth.uid());

  if not v_self then
    select name into v_disc from public.disciplines where id = v_sess.discipline_id;
    insert into public.announcements
      (title, body, author, audience, pinned, discipline_id, created_by,
       target_user_id, session_id)
    values (
      'You''re managing a track',
      format('You have been assigned to manage "%s" in %s.',
             v_sess.title, coalesce(v_disc, 'the Summit'))
        || case when cardinality(v_lines) > 0
             then ' You can only do one thing at a time, so an organizer took this off '
                  || 'your day: ' || array_to_string(v_lines, '; ') || '.'
             else '' end,
      'Summit Organizer', 'Personal', false,
      v_sess.discipline_id, auth.uid(), p_user_id, p_session_id);
  end if;

  return jsonb_build_object('outcome', 'assigned', 'replaced', v_replaced);
end;
$function$;

-- public.unassign_volunteer_from_session
CREATE OR REPLACE FUNCTION public.unassign_volunteer_from_session(p_session_id uuid, p_user_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_sess    public.sessions%rowtype;
  v_disc    text;
  v_removed int;
begin
  if not public.is_admin() then
    raise exception 'Only admins may unassign volunteers';
  end if;

  delete from public.session_volunteers
    where session_id = p_session_id and user_id = p_user_id;
  get diagnostics v_removed = row_count;
  if v_removed = 0 then
    return;  -- wasn't assigned; nothing to notify/clean up
  end if;

  select * into v_sess from public.sessions where id = p_session_id;
  select name into v_disc from public.disciplines where id = v_sess.discipline_id;

  -- Remove the stale "You're managing …" notice for this volunteer + session.
  -- Matches the session_id tag (new notices) and, as a fallback, older untagged
  -- ones by their title/body so pre-existing notices are cleaned up too.
  delete from public.announcements
   where target_user_id = p_user_id
     and (session_id = p_session_id
          or (session_id is null
              and title in ('You''re managing a session', 'You''re managing a track')
              and body like '%"' || coalesce(v_sess.title, '') || '"%'));

  insert into public.announcements
    (title, body, author, audience, pinned, discipline_id, created_by, target_user_id)
  values (
    'You''re no longer managing a track',
    format('You''re no longer managing "%s" in %s.',
           coalesce(v_sess.title, 'a track'), coalesce(v_disc, 'the Summit')),
    'Summit Organizer', 'Personal', false,
    v_sess.discipline_id, auth.uid(), p_user_id);
end;
$function$;

-- public.notify_organizers_of_coworker
CREATE OR REPLACE FUNCTION public.notify_organizers_of_coworker()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_sess public.sessions%rowtype;
  v_new  text;
begin
  select * into v_sess from public.sessions where id = new.session_id;
  select coalesce(nullif(full_name, ''), 'A volunteer') into v_new
    from public.profiles where id = new.user_id;

  insert into public.announcements
    (title, body, author, audience, pinned, discipline_id, created_by,
     target_user_id)
  select 'New co-organizer',
         format('%s is now helping you manage "%s".',
                coalesce(v_new, 'A volunteer'), v_sess.title),
         'Summit Organizer', 'Personal', false, v_sess.discipline_id,
         new.assigned_by, sv.user_id
    from public.session_volunteers sv
   where sv.session_id = new.session_id
     and sv.user_id <> new.user_id
     and sv.user_id is distinct from new.assigned_by;
  return null;
end;
$function$;

-- public.notify_session_cancelled
CREATE OR REPLACE FUNCTION public.notify_session_cancelled()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_disc text;
  v_when text;
begin
  -- Null when the discipline itself is being deleted (see above).
  select name into v_disc from public.disciplines where id = old.discipline_id;
  v_when := to_char(old.start_time::time, 'FMHH12:MI AM') || ' – '
         || to_char(old.end_time::time, 'FMHH12:MI AM');

  insert into public.announcements
    (title, body, author, audience, pinned, discipline_id, created_by,
     target_user_id)
  select 'Track cancelled',
         format('"%s" (%s%s) has been cancelled, so it was removed from your '
                || 'schedule.',
                old.title, v_when,
                case when v_disc is null then '' else ', ' || v_disc end),
         'Emerald Summit', 'Personal', false,
         case when v_disc is not null then old.discipline_id end, auth.uid(),
         people.user_id
    from (select user_id from public.registrations
           where session_id = old.id
          union
          select user_id from public.session_volunteers
           where session_id = old.id) people
   where people.user_id is distinct from auth.uid();
  return old;
end;
$function$;

-- public.profiles_role_downgrade
CREATE OR REPLACE FUNCTION public.profiles_role_downgrade()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_items    jsonb;
  v_sessions text;
  v_count    int;
  v_name     text;
begin
  if new.role is not distinct from old.role then
    return null;
  end if;
  v_items := public.apply_role_change(new.id, new.role, false);

  -- 6. Sessions they stopped managing → tell the other admins.
  select count(*),
         string_agg(format('"%s"%s', i->>'title',
                    case when not exists (
                           select 1 from public.session_volunteers sv
                            where sv.session_id = (i->>'session_id')::uuid)
                         then ' (nobody is managing it now)' else '' end),
                    ', ')
    into v_count, v_sessions
    from jsonb_array_elements(v_items) i
   where i->>'from' = 'managing';
  if v_count > 0 then
    v_name := coalesce(nullif(btrim(new.full_name), ''), new.email, 'Someone');
    insert into public.announcements
      (title, body, author, audience, pinned, discipline_id, created_by,
       target_user_id)
    select case when v_count = 1 then 'A track lost a manager'
                else 'Tracks lost a manager' end,
           format('%s changed from %s to %s, so they no longer manage %s. '
                  || 'Assign someone else on the track''s Volunteers tab.',
                  v_name, public.role_label(old.role),
                  public.role_label(new.role), v_sessions),
           'Emerald Summit', 'Personal', false, null, new.id, a.id
      from public.profiles a
     where a.role = 'admin' and a.id <> new.id;
  end if;
  return null;
end;
$function$;

-- public.announcement_author_from_profile
CREATE OR REPLACE FUNCTION public.announcement_author_from_profile()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  v_name text;
  v_role text;
begin
  if current_user <> 'authenticated' then
    return new;
  end if;
  select nullif(btrim(full_name), ''), role into v_name, v_role
    from public.profiles where id = auth.uid();
  new.author := coalesce(
    v_name,
    case when v_role = 'admin' then 'Summit Organizer' else 'Summit Volunteer' end);
  return new;
end;
$function$;

-- public.remove_session_registration
CREATE OR REPLACE FUNCTION public.remove_session_registration(p_session_id uuid, p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid  uuid := auth.uid();
  v_sess public.sessions%rowtype;
begin
  if v_uid is null or not public.can_see_session_roster(p_session_id) then
    raise exception 'Not authorized for this session roster';
  end if;
  if p_user_id = v_uid then
    return jsonb_build_object('outcome', 'cannot_remove_self');
  end if;

  delete from public.registrations
   where session_id = p_session_id and user_id = p_user_id;
  if not found then
    return jsonb_build_object('outcome', 'not_registered');
  end if;

  select * into v_sess from public.sessions where id = p_session_id;
  insert into public.announcements
    (title, body, author, audience, pinned, discipline_id, created_by,
     target_user_id)
  values (
    'Removed from a track',
    format('An organizer removed you from "%s", so it''s no longer on your '
           || 'schedule. If you think this was a mistake, contact the Summit '
           || 'team.', v_sess.title),
    'Emerald Summit', 'Personal', false, v_sess.discipline_id, v_uid,
    p_user_id);

  return jsonb_build_object('outcome', 'removed');
end;
$function$;

-- public.remove_team_member
CREATE OR REPLACE FUNCTION public.remove_team_member(p_session_id uuid, p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid  uuid := auth.uid();
  v_team public.teams%rowtype;
  v_sess public.sessions%rowtype;
  v_other text;
begin
  select t.* into v_team
    from public.registrations r
    join public.teams t on t.id = r.team_id
   where r.user_id = v_uid and r.session_id = p_session_id
   for update of t;
  if not found or v_team.owner_id is distinct from v_uid then
    return jsonb_build_object('outcome', 'not_owner');
  end if;
  if p_user_id = v_uid then
    return jsonb_build_object('outcome', 'cannot_remove_self');
  end if;

  update public.registrations
     set team_id = null, project_mode = null, project_name = null
   where user_id = p_user_id and session_id = p_session_id
     and team_id = v_team.id;
  if not found then
    return jsonb_build_object('outcome', 'not_member');
  end if;
  update public.teams
     set removed_user_ids = array_append(removed_user_ids, p_user_id)
   where id = v_team.id and not (p_user_id = any(removed_user_ids));

  select * into v_sess from public.sessions where id = p_session_id;
  -- Off the team, nobody covers for them at a team exhibit anymore.
  if v_sess.team_exhibit then
    select string_agg(format('"%s"', s.title), ' and '
                      order by public.schedule_time(s.start_time), s.id)
      into v_other
      from public.registrations r
      join public.sessions s on s.id = r.session_id
     where r.user_id = p_user_id and s.id <> p_session_id
       and public.schedule_time(v_sess.start_time) < public.schedule_time(s.end_time)
       and public.schedule_time(s.start_time) < public.schedule_time(v_sess.end_time);
  end if;
  insert into public.announcements
    (title, body, author, audience, pinned, discipline_id, created_by,
     target_user_id)
  values (
    'Removed from a team',
    format('The owner of "%s" removed you from their team for "%s". You''re '
           || 'still registered for the track. Open it to add your '
           || 'project details, go solo or join another team.',
           v_team.project_name, v_sess.title)
      || case when v_other is null then '' else format(
           ' Your exhibit overlaps with %s on your day, which only works with '
           || 'a team. Join another team or take one of them off your day.',
           v_other) end,
    'Emerald Summit', 'Personal', false, v_sess.discipline_id, v_uid,
    p_user_id);
  return jsonb_build_object('outcome', 'removed');
end;
$function$;

-- public.notify_team_owner
CREATE OR REPLACE FUNCTION public.notify_team_owner()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_sess public.sessions%rowtype;
begin
  if new.owner_id is null
     or new.owner_id is not distinct from old.owner_id then
    return null;
  end if;
  select * into v_sess from public.sessions where id = new.session_id;
  if not found then
    return null;
  end if;
  insert into public.announcements
    (title, body, author, audience, pinned, discipline_id, created_by,
     target_user_id)
  values (
    'You''re now a team owner',
    format('You''re now the owner of "%s" for "%s". On the track''s page you '
           || 'can remove members or hand the team over.',
           new.project_name, v_sess.title),
    'Emerald Summit', 'Personal', false, v_sess.discipline_id,
    -- Null once the previous owner's account is gone (they deleted it).
    (select u.id from auth.users u where u.id = auth.uid()), new.owner_id);
  return null;
end;
$function$;

commit;

-- Check, any time. Should return no rows:
--   select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
--   where n.nspname = 'public' and p.prokind = 'f'
--     and p.prosrc ~ '(Your session starts|Session assignment removed|Summit Admin|lost a manager'' *else *''Sessions|Removed from a session|Session cancelled|From the session page)';
