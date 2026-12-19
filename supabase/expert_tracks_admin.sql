-- Admins see and change which tracks an expert serves in (website Expert
-- verification, Dec 19, 2026). Experts can now pick tracks during sign-up
-- (the website's "Pick your tracks" step, through register_for_session as
-- before); an organizer checking them in Expert verification sees those
-- tracks and can add, remove or move them for the expert.
--
--   admin_expert_tracks()                      every expert's tracks (admins only)
--   admin_set_expert_tracks(user, session_ids) sets the expert's whole list
--
-- admin_set_expert_tracks replaces the expert's expert registrations with
-- exactly the tracks given, in one transaction, so a move (take one off, put
-- another on) is a single save. It is an organizer's override:
--   * it works while website registration is closed, and for an expert an
--     organizer has not verified yet;
--   * putting an expert back on a track they were removed from clears that
--     removal (an organizer decided it);
--   * a track they spectate becomes one they serve in as an expert.
-- It still refuses what cannot work on the day: a full track (raise its
-- capacity in the track editor first), a track the expert manages, and, while
-- summit_settings.schedule_conflicts_on is true, two tracks at the same time.
-- When anything changed, the expert gets one personal notice listing it.
--
-- Run after expert_beamentor.sql. Safe to re-run.

create or replace function public.admin_expert_tracks()
returns table (user_id uuid, session_id uuid, title text)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can see experts'' tracks';
  end if;
  return query
    select r.user_id, r.session_id, s.title
      from public.registrations r
      join public.sessions s on s.id = r.session_id
      join public.profiles p on p.id = r.user_id
     where r.participation_type = 'expert'
       and p.role = 'expert'
     order by r.user_id, public.schedule_time(s.start_time) nulls last, s.title;
end;
$$;

create or replace function public.admin_set_expert_tracks(
  p_user_id uuid,
  p_session_ids uuid[]
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid       uuid := auth.uid();
  v_ids       uuid[];
  v_added     uuid[];
  v_removed   uuid[];
  v_conflicts boolean;
  v_bad       uuid;
  v_title     text;
  v_other     text;
  v_body      text;
begin
  if v_uid is null or not public.is_admin() then
    raise exception 'Only admins can change an expert''s tracks';
  end if;

  -- The expert's row is locked so two organizers saving at once take turns.
  perform 1 from public.profiles
   where id = p_user_id and role = 'expert'
     and expert_status in ('pending', 'approved')
   for update;
  if not found then
    return jsonb_build_object('outcome', 'not_expert');
  end if;

  select coalesce(array_agg(distinct x), '{}') into v_ids
    from unnest(coalesce(p_session_ids, '{}')) x;

  select x into v_bad from unnest(v_ids) x
   where not exists (select 1 from public.sessions s where s.id = x) limit 1;
  if v_bad is not null then
    return jsonb_build_object('outcome', 'track_not_found');
  end if;

  select coalesce(array_agg(r.session_id), '{}') into v_removed
    from public.registrations r
   where r.user_id = p_user_id and r.participation_type = 'expert'
     and not (r.session_id = any (v_ids));

  select coalesce(array_agg(x), '{}') into v_added
    from unnest(v_ids) x
   where not exists (select 1 from public.registrations r
                      where r.user_id = p_user_id and r.session_id = x
                        and r.participation_type = 'expert');

  if cardinality(v_added) = 0 and cardinality(v_removed) = 0 then
    return jsonb_build_object('outcome', 'saved', 'added', 0, 'removed', 0);
  end if;

  -- Lock the added tracks' rows (same order every time) so a last seat can't
  -- be taken twice, as register_for_session does.
  perform 1 from public.sessions where id = any (v_added) order by id for update;

  -- A track they manage: a manager runs it, they don't also serve in it.
  select s.title into v_title
    from public.session_volunteers sv
    join public.sessions s on s.id = sv.session_id
   where sv.user_id = p_user_id and sv.session_id = any (v_added)
   limit 1;
  if v_title is not null then
    return jsonb_build_object('outcome', 'managing', 'title', v_title);
  end if;

  -- Full: every registration type counts, as in register_for_session. A track
  -- they already spectate keeps its seat, so it is never full for them.
  select s.title into v_title
    from public.sessions s
   where s.id = any (v_added)
     and not exists (select 1 from public.registrations r
                      where r.session_id = s.id and r.user_id = p_user_id)
     and (select count(*) from public.registrations r
           where r.session_id = s.id) >= s.capacity
   limit 1;
  if v_title is not null then
    return jsonb_build_object('outcome', 'full', 'title', v_title);
  end if;

  -- A spectator or participant seat on a team can't simply turn into an
  -- expert one: the team would lose a member.
  select s.title into v_title
    from public.registrations r
    join public.sessions s on s.id = r.session_id
   where r.user_id = p_user_id and r.session_id = any (v_added)
     and r.team_id is not null
   limit 1;
  if v_title is not null then
    return jsonb_build_object('outcome', 'on_team', 'title', v_title);
  end if;

  select coalesce(st.schedule_conflicts_on, true) into v_conflicts
    from public.summit_settings st limit 1;
  if coalesce(v_conflicts, true) then
    -- Each added track against everything else on their day afterwards: their
    -- other registrations that stay, the other added tracks, and the tracks
    -- they manage.
    with day as (
      select r.session_id as id from public.registrations r
       where r.user_id = p_user_id and not (r.session_id = any (v_removed))
      union
      select x from unnest(v_added) x
      union
      select sv.session_id from public.session_volunteers sv
       where sv.user_id = p_user_id
    )
    select a.title, b.title into v_title, v_other
      from public.sessions a
      join day on day.id <> a.id
      join public.sessions b on b.id = day.id
     where a.id = any (v_added)
       and public.schedule_time(a.start_time) < public.schedule_time(b.end_time)
       and public.schedule_time(b.start_time) < public.schedule_time(a.end_time)
     order by a.title, b.title
     limit 1;
    if v_title is not null then
      return jsonb_build_object('outcome', 'conflict', 'title', v_title,
                                'conflicting_title', v_other);
    end if;
  end if;

  delete from public.registrations
   where user_id = p_user_id and participation_type = 'expert'
     and session_id = any (v_removed);

  -- An organizer putting them back overrides an earlier removal.
  delete from public.session_removals
   where user_id = p_user_id and session_id = any (v_added);

  -- A seat they already hold (spectating, or participating without a team)
  -- becomes an expert seat; the rest are new.
  update public.registrations
     set participation_type = 'expert', answers = '{}'::jsonb,
         project_mode = null, project_name = null
   where user_id = p_user_id and session_id = any (v_added)
     and participation_type <> 'expert';

  insert into public.registrations (user_id, session_id, participation_type, answers)
  select p_user_id, x, 'expert', '{}'::jsonb
    from unnest(v_added) x
   where not exists (select 1 from public.registrations r
                      where r.user_id = p_user_id and r.session_id = x);

  v_body := 'A Summit organizer updated the tracks you serve in as an expert.';
  if cardinality(v_added) > 0 then
    v_body := v_body || ' Added: ' || (
      select string_agg(format('"%s"', s.title), ', '
                        order by public.schedule_time(s.start_time) nulls last, s.title)
        from public.sessions s where s.id = any (v_added)) || '.';
  end if;
  if cardinality(v_removed) > 0 then
    v_body := v_body || ' Removed: ' || (
      select string_agg(format('"%s"', s.title), ', '
                        order by public.schedule_time(s.start_time) nulls last, s.title)
        from public.sessions s where s.id = any (v_removed)) || '.';
  end if;
  v_body := v_body || ' If you have questions, contact the Summit team.';

  insert into public.announcements
    (title, body, author, audience, pinned, discipline_id, created_by,
     target_user_id)
  values ('Your tracks changed', v_body, 'Emerald Summit', 'Personal', false,
          null, v_uid, p_user_id);

  return jsonb_build_object('outcome', 'saved',
                            'added', cardinality(v_added),
                            'removed', cardinality(v_removed));
end;
$$;

revoke all on function public.admin_expert_tracks() from public, anon;
revoke all on function public.admin_set_expert_tracks(uuid, uuid[]) from public, anon;
grant execute on function public.admin_expert_tracks() to authenticated;
grant execute on function public.admin_set_expert_tracks(uuid, uuid[]) to authenticated;
