-- Emerald Summit: people exhibiting as a team can add another track at the
-- same time. Run AFTER content_reports_setup.sql. Safe to re-run.
--
-- The rule (organizers, Dec 27, 2026). sessions.team_exhibit marks TechVerse's
-- two exhibits. Someone participating in one WITH A TEAM may also add a track
-- that overlaps it, because a teammate can stay at the exhibit. It is the only
-- time conflict a person can override:
--   - Exhibiting solo (or with no team yet): the conflict stands.
--   - The order doesn't matter: joining the exhibit with a team while an
--     overlapping track is already on their day works the same way.
--   - Two other tracks at the same time still conflict with each other, and so
--     does anything the person manages.
--
-- 1. sessions.team_exhibit, also the last column of sessions_with_counts.
-- 2. register_for_session gains p_confirm_overlap. Without it an overlap the
--    rule allows comes back as 'conflict' with conflict_kind 'exhibit_team',
--    so the caller warns the person and sends it again confirmed. Builds that
--    don't know the parameter keep refusing. Other new kinds:
--    'exhibiting_solo' (at an exhibit alone, adding another track) and
--    'exhibit_needs_team' (adding an exhibit alone over another track).
-- 3. update_my_registration refuses going solo at an exhibit while a track
--    overlaps it ('exhibit_overlap', with conflicting_title).
-- 4. Bell notes, which the bell's own triggers also send as a push and an
--    email. They say who is away and when, never which track it is for:
--    a person's schedule is private to them.
--      "A teammate will be away"      to the rest of the team, with any time
--                                     when nobody would be at the exhibit
--      "A teammate is free again"     when that is no longer so
--      "Schedule change"              to the person, when an organizer moves a
--                                     track so that it overlaps their exhibit
--    "Teammate left" and "Removed from a team" say what it means for the
--    exhibit. Someone who joins a team hears who will already be away.
-- 5. my_exhibit_teams(): the caller's teams at an exhibit, who is away when,
--    and when nobody is there. For My Day, the track page and the warning.
-- 6. session_time_conflicts and resolve_schedule_conflicts leave allowed
--    overlaps alone.
--
-- Functions that existed before are the live definitions with only that added.

begin;

-- 1. Which tracks are team exhibits ------------------------------------------------
alter table public.sessions
  add column if not exists team_exhibit boolean not null default false;

update public.sessions set team_exhibit = true
 where discipline_id = 'techverse'
   and title in ('Computer Science Exhibits', 'Engineering Exhibits')
   and not team_exhibit;

create or replace view public.sessions_with_counts
  with (security_invoker = false) as
  select s.id, s.discipline_id, s.title, s.room, s.expert_name, s.start_time,
         s.end_time, s.capacity, s.description, s.created_by, s.created_at,
         s.updated_at, s.room_id, s.hero_image_url, s.page_blocks,
         s.participant_questions, s.max_team_size, s.project_prompt,
         s.participant_deadline, s.allow_eighth_graders,
         s.ask_participant_questions, s.ask_project_name,
         d.name as discipline_name,
         (select count(*) from public.registrations r where r.session_id = s.id)
           as enrolled,
         s.spectate_only,
         s.team_exhibit
    from public.sessions s
    join public.disciplines d on d.id = s.discipline_id;

-- 2. Who is away from an exhibit, and when -------------------------------------------
-- A track's time as minutes of the day; null while it has no usable time.
create or replace function private.track_minutes(p_start text, p_end text)
returns int4range language sql immutable set search_path = '' as $$
  select case when t.s < t.e then int4range(t.s, t.e) end
    from (select (extract(epoch from public.schedule_time(p_start)) / 60)::int as s,
                 (extract(epoch from public.schedule_time(p_end)) / 60)::int as e) t;
$$;

-- '9:30 AM to 10:30 AM and 11:00 AM to 12:00 PM'; null when there is none.
create or replace function private.minutes_label(p int4multirange)
returns text language sql immutable set search_path = '' as $$
  select string_agg(
           to_char(time '00:00' + lower(r) * interval '1 minute', 'FMHH12:MI AM')
           || ' to '
           || to_char(time '00:00' + upper(r) * interval '1 minute', 'FMHH12:MI AM'),
           ' and ' order by lower(r))
    from unnest(p) r;
$$;

-- [[570, 630]], for the website and the app.
create or replace function private.minutes_json(p int4multirange)
returns jsonb language sql immutable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_array(lower(r), upper(r)) order by lower(r)),
                  '[]'::jsonb)
    from unnest(p) r;
$$;

-- Each member of a team at an exhibit, with the times another track on their
-- day takes them away from it (empty when none). No rows for other teams.
create or replace function private.exhibit_away(p_team_id uuid)
returns table (user_id uuid, away int4multirange)
language sql stable security definer set search_path = '' as $$
  select m.user_id,
         coalesce((
           select range_agg(private.track_minutes(s.start_time, s.end_time)
                            * private.track_minutes(e.start_time, e.end_time))
             from public.registrations o
             join public.sessions s on s.id = o.session_id
            where o.user_id = m.user_id
              and s.id <> e.id
              and private.track_minutes(s.start_time, s.end_time)
                  && private.track_minutes(e.start_time, e.end_time)),
           '{}'::int4multirange)
    from public.registrations m
    join public.sessions e on e.id = m.session_id
   where m.team_id = p_team_id and e.team_exhibit;
$$;

-- The times when everyone on the team is away.
create or replace function private.exhibit_gap(p_team_id uuid)
returns int4multirange
language sql stable security definer set search_path = '' as $$
  select coalesce(range_intersect_agg(a.away), '{}'::int4multirange)
    from private.exhibit_away(p_team_id) a;
$$;

-- Whether two tracks a person is signed up for may overlap: at least one is an
-- exhibit they are at with a team, and neither is one they are at alone.
create or replace function private.exhibit_overlap_ok(p_user uuid, p_a uuid, p_b uuid)
returns boolean
language sql stable security definer set search_path = '' as $$
  select count(*) = 2
         and coalesce(bool_and(r.team_id is not null)
                        filter (where s.team_exhibit
                                  and r.participation_type = 'participant'), false)
    from public.registrations r
    join public.sessions s on s.id = r.session_id
   where r.user_id = p_user and r.session_id in (p_a, p_b);
$$;

-- 3. The notes ------------------------------------------------------------------------
-- Brings the team's notes about one member up to date: a new one when their
-- time away changed, "free again" when it ended, nothing when it is the same.
-- The old note goes, and with it an email not sent yet, so quick changes of
-- mind don't fill anyone's inbox. p_only limits it to one teammate.
create or replace function private.refresh_exhibit_away(
  p_team_id uuid, p_user uuid, p_only uuid default null)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_title constant text := 'A teammate will be away';
  v_team  public.teams%rowtype;
  v_sess  public.sessions%rowtype;
  v_away  int4multirange;
  v_gap   text;
  v_name  text;
  v_first text;
  v_old   text;
  v_mate  uuid;
begin
  select * into v_team from public.teams where id = p_team_id;
  select * into v_sess from public.sessions
   where id = v_team.session_id and team_exhibit;
  if not found then return; end if;
  select a.away into v_away from private.exhibit_away(p_team_id) a
   where a.user_id = p_user;
  if not found then return; end if;

  select coalesce(nullif(btrim(p.full_name), ''), 'A teammate') into v_name
    from public.profiles p where p.id = p_user;
  v_name := coalesce(v_name, 'A teammate');
  v_first := format('%s will be at another track from %s, during your team''s '
                    || 'exhibit "%s" (%s).',
                    v_name, private.minutes_label(v_away), v_team.project_name,
                    v_sess.title);
  v_gap := private.minutes_label(private.exhibit_gap(p_team_id));

  for v_mate in
    select m.user_id from public.registrations m
     where m.team_id = p_team_id and m.user_id <> p_user
       and (p_only is null or m.user_id = p_only)
  loop
    select a.body into v_old from public.announcements a
     where a.target_user_id = v_mate and a.created_by = p_user
       and a.session_id = v_sess.id and a.title = v_title
     order by a.created_at desc limit 1;
    if found then
      continue when not isempty(v_away) and starts_with(v_old, v_first);
      delete from public.announcements a
       where a.target_user_id = v_mate and a.created_by = p_user
         and a.session_id = v_sess.id and a.title = v_title;
    else
      continue when isempty(v_away);
    end if;

    insert into public.announcements
      (title, body, author, audience, pinned, discipline_id, created_by,
       target_user_id, session_id)
    values (
      case when isempty(v_away) then 'A teammate is free again' else v_title end,
      case
        when isempty(v_away) then
          format('%s no longer has another track during "%s", so they can be at '
                 || '"%s" the whole time.',
                 v_name, v_sess.title, v_team.project_name)
        when v_gap is null then
          v_first || ' Plan together so at least one of you is at your exhibit '
                  || 'the whole time.'
        else
          v_first || format(' As of now, nobody on your team will be at your '
                            || 'exhibit from %s. Decide together who can stay.', v_gap)
      end,
      'Emerald Summit', 'Personal', false, v_sess.discipline_id, p_user,
      v_mate, v_sess.id);
  end loop;
end;
$$;

-- Any sign-up, removal or change of team can change who is at an exhibit.
create or replace function private.notify_exhibit_away()
returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid := case when tg_op = 'DELETE' then old.user_id else new.user_id end;
  v_id   uuid;
begin
  -- Off a team: notes about them, and to them, no longer apply.
  if tg_op <> 'INSERT' and old.team_id is not null
     and (tg_op = 'DELETE' or new.team_id is distinct from old.team_id) then
    delete from public.announcements a
     where a.session_id = old.session_id
       and a.title = 'A teammate will be away'
       and (a.created_by = v_user or a.target_user_id = v_user);
  end if;
  if tg_op = 'UPDATE' and new.team_id is not distinct from old.team_id then
    return null;
  end if;

  for v_id in
    select r.team_id from public.registrations r
      join public.sessions e on e.id = r.session_id
     where r.user_id = v_user and r.team_id is not null and e.team_exhibit
  loop
    perform private.refresh_exhibit_away(v_id, v_user);
  end loop;

  -- New on a team: hear who was already going to be away.
  if tg_op <> 'DELETE' and new.team_id is not null then
    for v_id in
      select m.user_id from public.registrations m
       where m.team_id = new.team_id and m.user_id <> v_user
    loop
      perform private.refresh_exhibit_away(new.team_id, v_id, v_user);
    end loop;
  end if;
  return null;
exception
  -- A problem with a note never blocks the sign-up itself.
  when others then
    raise warning 'notify_exhibit_away failed: %', sqlerrm;
    return null;
end;
$$;

-- Named to run after registrations_notify_team_join and _leave.
drop trigger if exists registrations_notify_while_away on public.registrations;
create trigger registrations_notify_while_away
  after insert or delete or update of team_id on public.registrations
  for each row execute function private.notify_exhibit_away();

-- An organizer moves a track. notify_session_time_conflicts tells people to
-- take one of two clashing tracks off their day; for an overlap with their
-- team's exhibit they can keep both, so they and their team hear that instead.
create or replace function private.notify_exhibit_time_change()
returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  r record;
begin
  for r in
    select me.user_id, e.title as exhibit, e.id as exhibit_id, t.project_name,
           string_agg(format('"%s"', case when e.id = new.id then o.title else e.title end),
                      ' and ' order by o.start_time, o.id) as others
      from public.registrations me
      join public.sessions e on e.id = me.session_id and e.team_exhibit
      join public.teams t on t.id = me.team_id
      join public.registrations mine on mine.user_id = me.user_id and mine.session_id <> e.id
      join public.sessions o on o.id = mine.session_id
     where new.id in (e.id, o.id)
       and private.track_minutes(o.start_time, o.end_time)
           && private.track_minutes(e.start_time, e.end_time)
       and private.exhibit_overlap_ok(me.user_id, e.id, o.id)
     group by me.user_id, e.title, e.id, t.project_name
  loop
    insert into public.announcements
      (title, body, author, audience, pinned, discipline_id, created_by,
       target_user_id, session_id)
    values (
      'Schedule change',
      format('The time of "%s" changed to %s. It overlaps with %s, which is also '
             || 'on your day. You can keep both because you''re exhibiting as a '
             || 'team. Make sure a teammate is at "%s" while you''re away.',
             new.title, public.schedule_time_label(new.start_time, new.end_time),
             r.others, r.project_name),
      'Emerald Summit', 'Personal', false, new.discipline_id, auth.uid(),
      r.user_id, r.exhibit_id);
  end loop;

  for r in
    select distinct me.team_id, me.user_id
      from public.registrations me
      join public.sessions e on e.id = me.session_id and e.team_exhibit
     where me.team_id is not null
       and (e.id = new.id
            or exists (select 1 from public.registrations o
                        where o.user_id = me.user_id and o.session_id = new.id))
  loop
    perform private.refresh_exhibit_away(r.team_id, r.user_id);
  end loop;
  return null;
exception
  when others then
    raise warning 'notify_exhibit_time_change failed: %', sqlerrm;
    return null;
end;
$$;

drop trigger if exists sessions_notify_exhibit_time on public.sessions;
create trigger sessions_notify_exhibit_time
  after update of start_time, end_time on public.sessions
  for each row
  when (old.start_time is distinct from new.start_time
        or old.end_time is distinct from new.end_time)
  execute function private.notify_exhibit_time_change();

revoke all on function private.track_minutes(text, text) from public, anon, authenticated;
revoke all on function private.minutes_label(int4multirange) from public, anon, authenticated;
revoke all on function private.minutes_json(int4multirange) from public, anon, authenticated;
revoke all on function private.exhibit_away(uuid) from public, anon, authenticated;
revoke all on function private.exhibit_gap(uuid) from public, anon, authenticated;
revoke all on function private.exhibit_overlap_ok(uuid, uuid, uuid) from public, anon, authenticated;
revoke all on function private.refresh_exhibit_away(uuid, uuid, uuid) from public, anon, authenticated;
revoke all on function private.notify_exhibit_away() from public, anon, authenticated;
revoke all on function private.notify_exhibit_time_change() from public, anon, authenticated;

-- 4. For the screens ------------------------------------------------------------------
-- The caller's teams at an exhibit. Times are minutes of the day. A teammate's
-- time away comes without the track it is for.
create or replace function public.my_exhibit_teams()
returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'session_id', e.id,
           'title', e.title,
           'project_name', t.project_name,
           'team_code', t.code,
           'gaps', private.minutes_json(private.exhibit_gap(t.id)),
           'members', (
             select jsonb_agg(jsonb_build_object(
                      'name', coalesce(nullif(btrim(p.full_name), ''), 'A teammate'),
                      'is_me', a.user_id = auth.uid(),
                      'away', private.minutes_json(a.away))
                      order by a.user_id <> auth.uid(), p.full_name, a.user_id)
               from private.exhibit_away(t.id) a
               left join public.profiles p on p.id = a.user_id))
           order by e.start_time, e.title), '[]'::jsonb)
    from public.registrations r
    join public.sessions e on e.id = r.session_id and e.team_exhibit
    join public.teams t on t.id = r.team_id
   where r.user_id = auth.uid() and r.participation_type = 'participant';
$$;
revoke all on function public.my_exhibit_teams() from public, anon;
grant execute on function public.my_exhibit_teams() to authenticated;

-- 5. Signing up ------------------------------------------------------------------------
-- A new parameter makes a new function, so the old one goes first: with both,
-- a call without p_confirm_overlap would match either.
drop function if exists public.register_for_session(
  uuid, text, jsonb, text, text, text, uuid, text);

CREATE OR REPLACE FUNCTION public.register_for_session(p_session_id uuid, p_participation_type text DEFAULT 'participant'::text, p_answers jsonb DEFAULT '{}'::jsonb, p_project_mode text DEFAULT NULL::text, p_project_name text DEFAULT NULL::text, p_team_code text DEFAULT NULL::text, p_new_owner_id uuid DEFAULT NULL::uuid, p_intent text DEFAULT NULL::text, p_confirm_overlap boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid     uuid := auth.uid();
  v_sess    public.sessions%rowtype;
  v_reg     public.registrations%rowtype;
  v_count   int;
  v_clash   text;
  v_same    boolean;
  v_type    text := coalesce(p_participation_type, 'participant');
  v_name    text := nullif(btrim(coalesce(p_project_name, '')), '');
  v_pmode   text := p_project_mode;
  v_answers jsonb := coalesce(p_answers, '{}'::jsonb);
  v_code    text;
  v_team    public.teams%rowtype;
  v_team_id uuid;
  v_mode    text;
  v_solo    text;
  v_problem text;
  v_grade   int;
  v_cap     int;
  v_conflicts boolean;
  v_kind    text;
  -- Joining a team exhibit to take part, and whether with a team.
  v_exhibiting   boolean;
  v_exhibit_team boolean;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  if v_type not in ('participant', 'spectator', 'expert') then
    v_type := 'participant';
  end if;

  -- Already registered → toggle OFF. A team owner with teammates must hand the
  -- team over first.
  select * into v_reg from public.registrations
   where user_id = v_uid and session_id = p_session_id;
  if found then
    -- An add for a session they're already in changes nothing.
    if p_intent = 'add' then
      return jsonb_build_object('outcome', 'added');
    end if;
    if v_reg.team_id is not null then
      v_problem := public.team_hand_off(v_reg.team_id, p_new_owner_id);
      if v_problem is not null then
        return jsonb_build_object('outcome', v_problem);
      end if;
    end if;
    delete from public.registrations where id = v_reg.id;
    return jsonb_build_object('outcome', 'removed');
  end if;

  -- A remove for a session they've already left changes nothing.
  if p_intent = 'remove' then
    return jsonb_build_object('outcome', 'removed');
  end if;

  -- Registration closed (summit_settings.website_registration_open is off):
  -- no new sign-ups of any kind. Leaving a session (above) still works.
  -- Raised, not returned: older builds read an outcome they don't know as
  -- 'added', but show an error as an error.
  select st.max_participating, coalesce(st.schedule_conflicts_on, true)
    into v_cap, v_conflicts
    from public.summit_settings st limit 1;
  if not coalesce((select st.website_registration_open
                     from public.summit_settings st limit 1), false) then
    raise exception 'registration_closed'
      using hint = 'Registration will open on November 21st';
  end if;

  -- Lock the session row so two people can't both take its last seat: the
  -- second waits here until the first has inserted, then counts again.
  select * into v_sess from public.sessions where id = p_session_id for update;
  if not found then
    raise exception 'Session not found';
  end if;

  -- Only an approved expert can serve as one. Everyone else (including an
  -- expert still waiting for approval) gets 'expert_not_approved'.
  if v_type = 'expert' and not exists (
       select 1 from public.profiles
        where id = v_uid and role = 'expert' and expert_status = 'approved') then
    return jsonb_build_object('outcome', 'expert_not_approved');
  end if;

  -- Past the participant deadline: no new participants. Spectators and
  -- experts fall through to the normal capacity / cap / overlap checks.
  if v_type = 'participant'
     and v_sess.participant_deadline is not null
     and now() >= v_sess.participant_deadline then
    return jsonb_build_object('outcome', 'participation_closed',
                              'deadline', v_sess.participant_deadline);
  end if;

  -- Spectate-only tracks (fireside chats, panels): no participants at all.
  -- Returned as participation_closed, which every app and website build
  -- already handles; spectate_only tells newer builds why.
  if v_type = 'participant' and v_sess.spectate_only then
    return jsonb_build_object('outcome', 'participation_closed',
                              'spectate_only', true);
  end if;

  -- Middle schoolers: an 8th grader participates only where the session's
  -- leads ticked allow_eighth_graders; younger students only spectate.
  -- Spectating and serving as an expert are open to every grade. Raised, not
  -- returned, for the same reason as registration_closed.
  if v_type = 'participant' then
    v_grade := public.grade_number(
      (select p.details ->> 'grade' from public.profiles p where p.id = v_uid));
    if v_grade is not null and v_grade < 9
       and not (v_grade = 8 and v_sess.allow_eighth_graders) then
      if v_grade = 8 then
        raise exception 'eighth_grade_not_allowed'
          using hint = 'This session is not open to 8th graders. They can still spectate.';
      else
        raise exception 'middle_school_not_allowed'
          using hint = 'Participating is for high schoolers and, in some sessions, 8th graders.';
      end if;
    end if;
  end if;

  -- A track that asks nothing: no project, no answers.
  if v_type = 'participant' and not v_sess.ask_participant_questions then
    v_pmode := null;
    v_answers := '{}'::jsonb;
  end if;

  -- Validate the project choice before anything is written.
  if v_type = 'participant' and v_pmode is not null then
    if v_pmode in ('create', 'join') and v_sess.max_team_size < 2 then
      return jsonb_build_object('outcome', 'teams_not_allowed');
    elsif v_pmode in ('solo', 'create') and v_name is null
          and v_sess.ask_project_name then
      return jsonb_build_object('outcome', 'project_name_required');
    elsif v_pmode = 'join' then
      -- Ten wrong codes in 15 minutes and they wait, as in find_team. Raised,
      -- not returned: an app that doesn't know an outcome reads it as done.
      if (select count(*) from private.team_code_misses
           where user_id = v_uid
             and missed_at > now() - interval '15 minutes') >= 10 then
        raise exception 'too_many_tries'
          using hint = 'That''s a lot of codes that didn''t match. Wait 15 minutes and try again.';
      end if;
      select * into v_team from public.teams
       where code = public.normalize_team_code(p_team_code)
       for update;
      if not found then
        insert into private.team_code_misses (user_id) values (v_uid);
        return jsonb_build_object('outcome', 'team_not_found');
      elsif v_team.session_id <> p_session_id then
        return jsonb_build_object('outcome', 'team_wrong_session');
      elsif (select count(*) from public.registrations
              where team_id = v_team.id) >= v_sess.max_team_size then
        return jsonb_build_object('outcome', 'team_full');
      end if;
    elsif v_pmode not in ('solo', 'create', 'join') then
      raise exception 'Unknown project mode %', v_pmode;
    end if;
  end if;

  -- Capacity cap (all registration types count).
  select count(*) into v_count
    from public.registrations where session_id = p_session_id;
  if v_count >= v_sess.capacity then
    return jsonb_build_object('outcome', 'full');
  end if;

  -- Participating is capped (summit_settings.max_participating, 3 for now;
  -- null = no cap). Spectating and serving as an expert are not. Raised, not
  -- returned, for the same reason as registration_closed; the hint is the
  -- message to show. The person's profile row is locked first so two adds
  -- sent at once can't both slip under the cap.
  if v_type = 'participant' and v_cap is not null then
    perform 1 from public.profiles where id = v_uid for update;
    if (select count(*) from public.registrations
         where user_id = v_uid and participation_type = 'participant') >= v_cap then
      raise exception 'participation_limit_reached'
        using hint = format('You can participate in up to %s tracks for now. '
                            || 'You can still spectate as many as you like.', v_cap);
    end if;
  end if;

  if v_conflicts then
    -- No double-booking: reject if it overlaps a session already in the plan.
    -- The one exception is a team exhibit (sessions.team_exhibit): a person
    -- there with a team can add another track, since a teammate can stay.
    -- Alone at an exhibit, the conflict stands, whichever was added first.
    v_exhibiting := v_sess.team_exhibit and v_type = 'participant';
    v_exhibit_team := v_exhibiting and coalesce(v_pmode in ('create', 'join'), false);
    select s.title,
           case when s.team_exhibit and r.participation_type = 'participant'
                     and r.team_id is null then 'exhibiting_solo'
                when v_exhibiting then 'exhibit_needs_team'
                else 'registered' end
      into v_clash, v_kind
      from public.registrations r
      join public.sessions s on s.id = r.session_id
     where r.user_id = v_uid
       and public.schedule_time(v_sess.start_time) < public.schedule_time(s.end_time)
       and public.schedule_time(s.start_time) < public.schedule_time(v_sess.end_time)
       and (
         -- Neither side is a team's exhibit ...
         not (v_exhibit_team
              or (s.team_exhibit and r.participation_type = 'participant'
                  and r.team_id is not null))
         -- ... or one side is an exhibit they are at alone.
         or (v_exhibiting and not v_exhibit_team)
         or (s.team_exhibit and r.participation_type = 'participant'
             and r.team_id is null))
     order by public.schedule_time(s.start_time), s.id
     limit 1;
    if v_clash is not null then
      return jsonb_build_object('outcome', 'conflict',
                                'conflicting_title', v_clash,
                                'conflict_kind', v_kind);
    end if;

    -- Nor one the caller manages (session_volunteers), whatever the
    -- registration type, this session included: a manager runs a session, they
    -- don't also sign up for it. Same-session first, for the clearer message.
    select s.title, s.id = p_session_id into v_clash, v_same
      from public.session_volunteers sv
      join public.sessions s on s.id = sv.session_id
     where sv.user_id = v_uid
       and (s.id = p_session_id
            or (v_sess.start_time::time < s.end_time::time
                and s.start_time::time  < v_sess.end_time::time))
     order by s.id = p_session_id desc
     limit 1;
    if v_clash is not null then
      return jsonb_build_object(
        'outcome', 'conflict',
        'conflicting_title', v_clash,
        'conflict_kind', case when v_same then 'managing_this' else 'managing' end);
    end if;

    -- Whatever still overlaps is allowed because of a team exhibit, once the
    -- person has seen the warning (p_confirm_overlap). A build without the
    -- warning never sends it, so it shows its usual time conflict message.
    if not coalesce(p_confirm_overlap, false) then
      select s.title into v_clash
        from public.registrations r
        join public.sessions s on s.id = r.session_id
       where r.user_id = v_uid
         and public.schedule_time(v_sess.start_time) < public.schedule_time(s.end_time)
         and public.schedule_time(s.start_time) < public.schedule_time(v_sess.end_time)
       order by s.team_exhibit desc, public.schedule_time(s.start_time), s.id
       limit 1;
      if v_clash is not null then
        return jsonb_build_object('outcome', 'conflict',
                                  'conflicting_title', v_clash,
                                  'conflict_kind', 'exhibit_team');
      end if;
    end if;
  else
    -- Time conflicts are off while track times are not final
    -- (summit_settings.schedule_conflicts_on). A manager still can't sign up
    -- for the track they run.
    if exists (select 1 from public.session_volunteers sv
                where sv.user_id = v_uid and sv.session_id = p_session_id) then
      return jsonb_build_object(
        'outcome', 'conflict',
        'conflicting_title', v_sess.title,
        'conflict_kind', 'managing_this');
    end if;
  end if;

  if v_type = 'participant' then
    case v_pmode
      when 'solo' then
        v_mode := 'solo';
        v_solo := v_name;
      when 'create' then
        v_code := public.new_team_code(public.team_code_prefix(v_sess.discipline_id));
        insert into public.teams
          (session_id, code, project_name, created_by, owner_id)
          values (p_session_id, v_code,
                  coalesce(v_name, public.default_team_name(v_uid, v_code)),
                  v_uid, v_uid)
          returning * into v_team;
        v_mode := 'team';
        v_team_id := v_team.id;
      when 'join' then
        v_mode := 'team';
        v_team_id := v_team.id;
      else
        null; -- no project: an older app build, or a track that asks nothing
    end case;
  end if;

  insert into public.registrations
    (user_id, session_id, participation_type, answers,
     project_mode, project_name, team_id)
    values (v_uid, p_session_id, v_type, v_answers,
            v_mode, v_solo, v_team_id);

  return jsonb_build_object(
    'outcome', 'added',
    'team_code', v_team.code,
    'project_name', coalesce(v_team.project_name, v_solo));
end;
$function$;

grant execute on function public.register_for_session(
  uuid, text, jsonb, text, text, text, uuid, text, boolean) to authenticated;

-- 6. Leaving or changing a team ----------------------------------------------------------
CREATE OR REPLACE FUNCTION public.update_my_registration(p_session_id uuid, p_answers jsonb, p_project_mode text, p_project_name text DEFAULT NULL::text, p_team_code text DEFAULT NULL::text, p_new_owner_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid     uuid := auth.uid();
  v_reg     public.registrations%rowtype;
  v_sess    public.sessions%rowtype;
  v_team    public.teams%rowtype;
  v_name    text := nullif(btrim(coalesce(p_project_name, '')), '');
  v_code    text;
  v_problem text;
  v_clash   text;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;
  if p_answers is null or jsonb_typeof(p_answers) <> 'object' then
    raise exception 'Answers must be a JSON object';
  end if;

  select * into v_reg from public.registrations
   where user_id = v_uid and session_id = p_session_id
     and participation_type = 'participant';
  if not found then
    return jsonb_build_object('outcome', 'not_registered');
  end if;
  select * into v_sess from public.sessions where id = p_session_id;

  -- Validate the destination before touching the current team. A solo-only
  -- session (max_team_size 1) refuses new teams and joins; anyone already on
  -- a team from before the switch can stay on it or go solo.
  if p_project_mode = 'create' and v_sess.max_team_size < 2 then
    return jsonb_build_object('outcome', 'teams_not_allowed');
  end if;
  case p_project_mode
    when 'solo', 'create' then
      if v_name is null and v_sess.ask_project_name
         and v_sess.ask_participant_questions then
        return jsonb_build_object('outcome', 'project_name_required');
      end if;
    when 'join' then
      -- Ten wrong codes in 15 minutes and they wait, as in find_team. Raised,
      -- not returned: an app that doesn't know an outcome reads it as done.
      if (select count(*) from private.team_code_misses
           where user_id = v_uid
             and missed_at > now() - interval '15 minutes') >= 10 then
        raise exception 'too_many_tries'
          using hint = 'That''s a lot of codes that didn''t match. Wait 15 minutes and try again.';
      end if;
      select * into v_team from public.teams
       where code = public.normalize_team_code(p_team_code)
       for update;
      if not found then
        insert into private.team_code_misses (user_id) values (v_uid);
        return jsonb_build_object('outcome', 'team_not_found');
      elsif v_team.session_id <> p_session_id then
        return jsonb_build_object('outcome', 'team_wrong_session');
      elsif v_team.id is distinct from v_reg.team_id
            and v_sess.max_team_size < 2 then
        return jsonb_build_object('outcome', 'teams_not_allowed');
      elsif v_team.id is distinct from v_reg.team_id
            and (select count(*) from public.registrations
                  where team_id = v_team.id) >= v_sess.max_team_size then
        return jsonb_build_object('outcome', 'team_full');
      end if;
    when 'stay' then
      select * into v_team from public.teams where id = v_reg.team_id;
      if not found then
        return jsonb_build_object('outcome', 'no_team');
      end if;
    else
      raise exception 'Unknown project mode %', p_project_mode;
  end case;

  -- Going solo at a team exhibit means being there the whole time, so tracks
  -- that overlap it come off their day first (register_for_session has the
  -- same rule).
  if p_project_mode = 'solo' and v_reg.project_mode is distinct from 'solo'
     and v_sess.team_exhibit
     and coalesce((select st.schedule_conflicts_on
                     from public.summit_settings st limit 1), true) then
    select s.title into v_clash
      from public.registrations r
      join public.sessions s on s.id = r.session_id
     where r.user_id = v_uid and s.id <> p_session_id
       and public.schedule_time(v_sess.start_time) < public.schedule_time(s.end_time)
       and public.schedule_time(s.start_time) < public.schedule_time(v_sess.end_time)
     order by public.schedule_time(s.start_time), s.id
     limit 1;
    if v_clash is not null then
      return jsonb_build_object('outcome', 'exhibit_overlap',
                                'conflicting_title', v_clash);
    end if;
  end if;

  -- Leaving the current team? An owner with teammates hands it over first.
  if v_reg.team_id is not null
     and p_project_mode <> 'stay'
     and v_team.id is distinct from v_reg.team_id then
    v_problem := public.team_hand_off(v_reg.team_id, p_new_owner_id);
    if v_problem is not null then
      return jsonb_build_object('outcome', v_problem);
    end if;
  end if;

  case p_project_mode
    when 'solo' then
      update public.registrations
         set answers = p_answers, project_mode = 'solo',
             project_name = v_name, team_id = null
       where id = v_reg.id;
      return jsonb_build_object('outcome', 'updated', 'project_name', v_name);
    when 'create' then
      v_code := public.new_team_code(public.team_code_prefix(v_sess.discipline_id));
      insert into public.teams
        (session_id, code, project_name, created_by, owner_id)
        values (p_session_id, v_code,
                coalesce(v_name, public.default_team_name(v_uid, v_code)),
                v_uid, v_uid)
        returning * into v_team;
    when 'stay' then
      if v_name is not null and v_name <> v_team.project_name then
        update public.teams set project_name = v_name
         where id = v_team.id
        returning * into v_team;
      end if;
    else
      null; -- 'join': v_team already resolved
  end case;

  update public.registrations
     set answers = p_answers, project_mode = 'team',
         project_name = null, team_id = v_team.id
   where id = v_reg.id;
  return jsonb_build_object('outcome', 'updated',
                            'team_code', v_team.code,
                            'project_name', v_team.project_name);
end;
$function$;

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
           || 'still registered for the session — open it to add your '
           || 'project details, or to go solo or join another team.',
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

CREATE OR REPLACE FUNCTION public.notify_team_leave()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_team   public.teams%rowtype;
  v_sess   public.sessions%rowtype;
  v_name   text;
  v_actor  uuid := auth.uid();
  v_self   boolean;
  v_gap    text;
begin
  if old.team_id is null
     or (tg_op = 'UPDATE' and new.team_id is not distinct from old.team_id) then
    return null;
  end if;
  -- A session being deleted takes its registrations with it; stay quiet.
  select * into v_sess from public.sessions where id = old.session_id;
  if not found then
    return null;
  end if;
  -- The last member leaving deletes the team (earlier trigger); no one to tell.
  select * into v_team from public.teams where id = old.team_id;
  if not found then
    return null;
  end if;
  -- Never their email: teammates only ever see names.
  select nullif(btrim(full_name), '') into v_name
    from public.profiles where id = old.user_id;
  v_name := coalesce(v_name, 'A teammate');
  -- They left on their own (or their account was deleted) vs. were removed.
  v_self := v_actor is null or v_actor = old.user_id;

  -- At a team exhibit, say so if that leaves a time with nobody there.
  v_gap := private.minutes_label(private.exhibit_gap(old.team_id));

  insert into public.announcements
    (title, body, author, audience, pinned, discipline_id, created_by,
     target_user_id)
  select case when v_self then 'Teammate left' else 'Teammate removed' end,
         case when v_self
           then format('%s left your team "%s" for "%s".',
                       v_name, v_team.project_name, v_sess.title)
           else format('%s was removed from your team "%s" for "%s".',
                       v_name, v_team.project_name, v_sess.title)
         end
         || case when v_gap is null then '' else format(
              ' Nobody left on your team will be at your exhibit from %s, so '
              || 'someone needs to change plans.', v_gap) end,
         -- created_by is the acting user, or null once their account is gone: it
         -- references auth.users, so naming someone who is deleting their own
         -- account would block the deletion.
         'Emerald Summit', 'Personal', false, v_sess.discipline_id,
         (select u.id from auth.users u where u.id = v_actor), r.user_id
    from public.registrations r
   where r.team_id = old.team_id
     and r.user_id <> old.user_id
     and r.user_id is distinct from v_actor;
  return null;
end;
$function$;

-- 7. Organizers' conflict checks leave allowed overlaps alone ------------------------------
CREATE OR REPLACE FUNCTION public.resolve_schedule_conflicts(p_apply boolean DEFAULT false)
 RETURNS TABLE(person_id uuid, person_name text, removed_track text, removed_as text, removed_time text, kept_track text, kept_as text, kept_time text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_user uuid;
  v_kept uuid[];
  r      record;
  k      record;
begin
  if p_apply and not coalesce(
       (select st.schedule_conflicts_on from public.summit_settings st limit 1),
       false) then
    raise exception 'Turn on summit_settings.schedule_conflicts_on first, so '
                    'no new overlaps come in while this runs.';
  end if;

  for v_user in
    select distinct reg.user_id from public.registrations reg order by 1
  loop
    -- Tracks they manage are kept no matter what.
    v_kept := array(select sv.session_id from public.session_volunteers sv
                     where sv.user_id = v_user);

    for r in
      select reg.id, reg.session_id, reg.participation_type,
             s.title, s.discipline_id,
             public.schedule_time(s.start_time) as t_start,
             public.schedule_time(s.end_time)   as t_end,
             s.start_time, s.end_time
        from public.registrations reg
        join public.sessions s on s.id = reg.session_id
       where reg.user_id = v_user
       order by case reg.participation_type
                  when 'expert' then 0 when 'participant' then 1 else 2 end,
                exists (select 1 from public.registrations mate
                         where reg.team_id is not null
                           and mate.team_id = reg.team_id
                           and mate.user_id <> reg.user_id) desc,
                reg.created_at, reg.session_id
    loop
      select s.title, s.start_time, s.end_time,
             coalesce(kr.participation_type, 'manager') as kind
        into k
        from public.sessions s
        left join public.registrations kr
          on kr.session_id = s.id and kr.user_id = v_user
       where s.id = any(v_kept)
         and r.t_start is not null and r.t_end is not null
         and public.schedule_time(s.start_time) < r.t_end
         and r.t_start < public.schedule_time(s.end_time)
         and not private.exhibit_overlap_ok(v_user, r.session_id, s.id)
       order by public.schedule_time(s.start_time), s.id
       limit 1;

      if not found then
        v_kept := v_kept || r.session_id;
        continue;
      end if;

      person_id     := v_user;
      person_name   := (select p.full_name from public.profiles p where p.id = v_user);
      removed_track := r.title;
      removed_as    := r.participation_type;
      removed_time  := public.schedule_time_label(r.start_time, r.end_time);
      kept_track    := k.title;
      kept_as       := k.kind;
      kept_time     := public.schedule_time_label(k.start_time, k.end_time);
      return next;

      if p_apply then
        delete from public.registrations where id = r.id;
        insert into public.announcements
          (title, body, author, audience, pinned, discipline_id, created_by,
           target_user_id, session_id)
        values (
          'Schedule change',
          format('Track times are now final. "%s" (%s) overlaps with "%s" (%s), '
                 || 'which you %s, so "%s" was taken off your day. You can '
                 || 'add another track that fits from the Explore tab.',
                 r.title, public.schedule_time_label(r.start_time, r.end_time),
                 k.title, public.schedule_time_label(k.start_time, k.end_time),
                 case k.kind
                   when 'manager' then 'are managing'
                   when 'expert' then 'are serving as an expert for'
                   when 'participant' then 'are participating in'
                   else 'are spectating' end,
                 r.title),
          'Emerald Summit', 'Personal', false, r.discipline_id, null,
          v_user, r.session_id);
      end if;
    end loop;
  end loop;
end;
$function$;

CREATE OR REPLACE FUNCTION public.session_time_conflicts(p_session_id uuid, p_start text, p_end text)
 RETURNS TABLE(user_id uuid, full_name text, other_title text, other_time text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with people as (
    select reg.user_id from public.registrations reg
     where reg.session_id = p_session_id
    union
    select sv.user_id from public.session_volunteers sv
     where sv.session_id = p_session_id
  ), other as (
    select reg.user_id, reg.session_id from public.registrations reg
     where reg.session_id <> p_session_id
    union
    select sv.user_id, sv.session_id from public.session_volunteers sv
     where sv.session_id <> p_session_id
  )
  select distinct on (pe.user_id)
         pe.user_id, pr.full_name, s2.title,
         public.schedule_time_label(s2.start_time, s2.end_time)
    from people pe
    join other o on o.user_id = pe.user_id
    join public.sessions s2 on s2.id = o.session_id
    left join public.profiles pr on pr.id = pe.user_id
   where (public.is_admin() or public.can_manage_discipline(
           (select s.discipline_id from public.sessions s where s.id = p_session_id)))
     and public.schedule_time(p_start) is not null
     and public.schedule_time(p_end) is not null
     and public.schedule_time(p_start) < public.schedule_time(s2.end_time)
     and public.schedule_time(s2.start_time) < public.schedule_time(p_end)
     and not private.exhibit_overlap_ok(pe.user_id, p_session_id, s2.id)
   order by pe.user_id, public.schedule_time(s2.start_time), s2.id;
$function$;

-- The resolver is for the dashboard only (schedule_conflict_resolver.sql).
revoke all on function public.resolve_schedule_conflicts(boolean) from public, anon, authenticated;

commit;
