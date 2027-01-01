-- Emerald Summit: the backend fixes from the Dec 31, 2026 checkup.
-- Run AFTER summit_day_blocks.sql. Safe to re-run.
--
-- 1. Deleting an account works for someone who is on a team with others. The
--    notices to their teammates ("Teammate left", "You're now a team owner")
--    named the deleted account as their author, which stopped the deletion.
--    delete_my_account() also clears the person's rows in broadcast_emails and
--    one_time_emails. Someone who deletes and signs up again can get a one-time
--    email a second time.
-- 2. A teammate who has no name shows as "A teammate" to the others, in a
--    team's list, its notices, the hand-off and a report. It was their email.
--    (notify_team_leave, in section 1, has this too.)
-- 3. register_for_session and update_my_registration count wrong team codes
--    and stop after 10 in 15 minutes, like find_team already does. The website
--    and the app look a code up first, so people see no change.
-- 4. "A teammate will be away" and "A teammate is free again" push at most 6
--    times in 10 minutes to one person. The bell still gets every one.
-- 5. A Team profile's photo has to be a /team/ file or in this project's own
--    team_photos bucket.
-- 6. resolve_schedule_conflicts() stays closed to everyone but the dashboard.
--    It is today; this says it again in case a later file drops and recreates it.
--
-- Every function is the live definition of Dec 31, 2026 with only that changed.
-- The newest older file that defines each one has the same change, so re-running
-- that one doesn't undo this. Running this file deletes or edits no rows.

begin;

-- 1. Deleting an account, on a team or not ----------------------------------------
CREATE OR REPLACE FUNCTION public.delete_my_account(p_future_programs boolean DEFAULT false)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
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
    format('You''re now the owner of "%s" for "%s". From the session page you '
           || 'can remove members or hand the team over.',
           new.project_name, v_sess.title),
    'Emerald Summit', 'Personal', false, v_sess.discipline_id,
    -- Null once the previous owner's account is gone (they deleted it).
    (select u.id from auth.users u where u.id = auth.uid()), new.owner_id);
  return null;
end;
$function$;

-- 2. A teammate without a name is "A teammate", never their email -----------------
CREATE OR REPLACE FUNCTION public.fetch_my_project(p_session_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_reg  public.registrations%rowtype;
  v_team public.teams%rowtype;
  v_max  int;
begin
  select * into v_reg from public.registrations
   where user_id = auth.uid() and session_id = p_session_id;
  if not found then
    return null;
  end if;
  select max_team_size into v_max from public.sessions where id = p_session_id;
  if v_reg.team_id is null then
    return jsonb_build_object('mode', v_reg.project_mode,
                              'project_name', v_reg.project_name,
                              'max_team_size', v_max);
  end if;
  select * into v_team from public.teams where id = v_reg.team_id;
  return jsonb_build_object(
    'mode', 'team',
    'project_name', v_team.project_name,
    'team_code', v_team.code,
    'is_owner', v_team.owner_id = auth.uid(),
    'max_team_size', v_max,
    'members', coalesce((
      select jsonb_agg(coalesce(nullif(btrim(p.full_name), ''), 'A teammate')
                       order by r.created_at, r.user_id)
        from public.registrations r
        join public.profiles p on p.id = r.user_id
       where r.team_id = v_team.id), '[]'::jsonb),
    'member_details', coalesce((
      select jsonb_agg(jsonb_build_object(
                         'id', r.user_id,
                         'name', coalesce(nullif(btrim(p.full_name), ''), 'A teammate'),
                         'is_owner', r.user_id = v_team.owner_id)
                       order by r.created_at, r.user_id)
        from public.registrations r
        join public.profiles p on p.id = r.user_id
       where r.team_id = v_team.id), '[]'::jsonb));
end;
$function$;

CREATE OR REPLACE FUNCTION public.notify_team_join()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_team   public.teams%rowtype;
  v_sess   public.sessions%rowtype;
  v_joiner text;
begin
  if new.team_id is null
     or (tg_op = 'UPDATE' and new.team_id is not distinct from old.team_id) then
    return null;
  end if;
  select * into v_team from public.teams where id = new.team_id;
  select * into v_sess from public.sessions where id = new.session_id;
  -- Never their email: teammates only ever see names.
  select nullif(btrim(full_name), '') into v_joiner
    from public.profiles where id = new.user_id;

  insert into public.announcements
    (title, body, author, audience, pinned, discipline_id, created_by,
     target_user_id)
  select 'New teammate',
         format('%s joined your team "%s" for "%s".',
                coalesce(v_joiner, 'Someone'), v_team.project_name,
                v_sess.title),
         'Emerald Summit', 'Personal', false, v_sess.discipline_id,
         new.user_id, r.user_id
    from public.registrations r
   where r.team_id = new.team_id
     and r.user_id <> new.user_id;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.apply_role_change(p_user uuid, p_new_role text, p_dry_run boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_keep_participant boolean := p_new_role in ('participant', 'volunteer', 'admin');
  v_keep_expert      boolean := p_new_role = 'expert';
  v_keep_managing    boolean := p_new_role in ('volunteer', 'admin');
  v_items  jsonb := '[]'::jsonb;
  v_item   jsonb;
  v_team   public.teams%rowtype;
  v_next   text;
  r        record;
begin
  for r in
    select reg.id, reg.session_id, reg.participation_type, reg.team_id,
           s.title, s.start_time
      from public.registrations reg
      join public.sessions s on s.id = reg.session_id
     where reg.user_id = p_user
       and ((reg.participation_type = 'participant' and not v_keep_participant)
         or (reg.participation_type = 'expert' and not v_keep_expert))
     order by s.start_time, s.title
  loop
    v_item := jsonb_build_object('session_id', r.session_id, 'title', r.title,
                                 'from', r.participation_type,
                                 'to', 'spectator');
    if r.team_id is not null then
      select * into v_team from public.teams where id = r.team_id;
      if v_team.owner_id = p_user then
        -- Same pick as cleanup_empty_team: the teammate who joined first.
        select coalesce(nullif(btrim(p.full_name), ''), 'A teammate') into v_next
          from public.registrations o
          join public.profiles p on p.id = o.user_id
         where o.team_id = r.team_id and o.user_id <> p_user
         order by o.created_at, o.user_id
         limit 1;
        v_item := v_item || jsonb_build_object('team', case
          when v_next is null then
            jsonb_build_object('action', 'deleted',
                               'project_name', v_team.project_name,
                               'code', v_team.code)
          else
            jsonb_build_object('action', 'handed_off',
                               'project_name', v_team.project_name,
                               'to_name', v_next)
          end);
      else
        v_item := v_item || jsonb_build_object('team', jsonb_build_object(
          'action', 'left', 'project_name', v_team.project_name));
      end if;
    end if;
    if not p_dry_run then
      -- Leaving the team fires cleanup_empty_team (hand-off or delete) and
      -- the usual teammate notices.
      update public.registrations
         set participation_type = 'spectator', project_mode = null,
             project_name = null, team_id = null, answers = '{}'::jsonb
       where id = r.id;
    end if;
    v_items := v_items || jsonb_build_array(v_item);
  end loop;

  if not v_keep_managing then
    for r in
      select sv.session_id, s.title, s.capacity,
             exists (select 1 from public.registrations x
                      where x.session_id = sv.session_id
                        and x.user_id = p_user) as registered,
             (select count(*) from public.registrations x
               where x.session_id = sv.session_id) as taken
        from public.session_volunteers sv
        join public.sessions s on s.id = sv.session_id
       where sv.user_id = p_user
       order by s.start_time, s.title
    loop
      v_item := jsonb_build_object('session_id', r.session_id,
                                   'title', r.title, 'from', 'managing',
                                   'to', case
                                     when r.registered then 'unchanged'
                                     when r.taken < r.capacity then 'spectator'
                                     else 'dropped' end);
      if not p_dry_run then
        delete from public.session_volunteers
         where session_id = r.session_id and user_id = p_user;
        -- Their "You're managing …" notice for it, as unassigning does.
        delete from public.announcements
         where target_user_id = p_user and session_id = r.session_id;
        if not r.registered and r.taken < r.capacity then
          insert into public.registrations
            (user_id, session_id, participation_type)
          values (p_user, r.session_id, 'spectator');
        end if;
      end if;
      v_items := v_items || jsonb_build_array(v_item);
    end loop;
  end if;

  return v_items;
end;
$function$;

CREATE OR REPLACE FUNCTION public.submit_content_report(p_id uuid, p_target text, p_target_id text, p_reason text, p_details text DEFAULT ''::text, p_person uuid DEFAULT NULL::uuid, p_app text DEFAULT ''::text)
 RETURNS TABLE(id uuid, ticket_no bigint)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
declare
  v_user     uuid := auth.uid();
  v_details  text := btrim(coalesce(p_details, ''));
  v_uuid     uuid;
  v_reason   text;
  v_name     text;
  v_owner    uuid;  -- whose profile it is, so nobody reports their own
  v_reported jsonb;
  v_team     public.teams%rowtype;
  v_row      public.bug_reports;
begin
  if v_user is null then
    raise exception 'not_signed_in';
  end if;
  if p_id is null then
    raise exception 'missing_id';
  end if;
  v_reason := case p_reason
    when 'inappropriate' then 'Inappropriate words or photo'
    when 'bullying'      then 'Bullying or harassment'
    when 'impersonation' then 'Pretending to be someone else'
    when 'false_info'    then 'False information'
    when 'other'         then 'Something else'
  end;
  if v_reason is null then
    raise exception 'bad_reason';
  end if;
  if p_reason = 'other' and v_details = '' then
    raise exception 'details_required';
  end if;
  if length(v_details) > 2000 then
    raise exception 'too_long';
  end if;
  if (select count(*) from public.bug_reports b
       where b.user_id = v_user and b.kind = 'content'
         and b.created_at > now() - interval '1 hour') >= 10 then
    raise exception 'too_many_reports';
  end if;

  if p_target_id ~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then
    v_uuid := p_target_id::uuid;
  end if;

  if p_target = 'team_member' then
    select jsonb_build_object(
             'type', 'Summit Team profile', 'team_member_id', t.id,
             'name', t.name, 'role', t.role, 'bio', t.bio, 'photo_url', t.photo_url),
           t.user_id
      into v_reported, v_owner
      from public.team_members t
     where t.id = p_target_id;

  elsif p_target = 'project' then
    -- Only the caller's own team, so nobody can look a team up through this.
    select t.* into v_team
      from public.registrations r
      join public.teams t on t.id = r.team_id
     where r.user_id = v_user and r.session_id = v_uuid;
    if found then
      if p_person is not null then
        select coalesce(nullif(btrim(p.full_name), ''), 'A teammate') into v_name
          from public.registrations r
          join public.profiles p on p.id = r.user_id
         where r.team_id = v_team.id and r.user_id = p_person;
      end if;
      if p_person is null or v_name is not null then
        v_owner := p_person;
        v_reported := jsonb_build_object(
          'type', case when p_person is null then 'Team project' else 'Person on a team' end,
          'user_id', p_person, 'name', coalesce(v_name, v_team.project_name),
          'project_name', v_team.project_name, 'team_code', v_team.code,
          'track', (select s.title from public.sessions s where s.id = v_uuid),
          'members', (
            select jsonb_agg(jsonb_build_object(
                     'id', r.user_id,
                     'name', coalesce(nullif(btrim(p.full_name), ''), 'A teammate'),
                     'is_owner', r.user_id = v_team.owner_id)
                     order by r.created_at, r.user_id)
              from public.registrations r
              join public.profiles p on p.id = r.user_id
             where r.team_id = v_team.id));
      end if;
    end if;
  else
    raise exception 'bad_target';
  end if;

  if v_reported is null then
    raise exception 'target_not_found';
  end if;
  if v_owner = v_user then
    raise exception 'own_content';
  end if;

  insert into public.bug_reports
    (id, user_id, kind, reporter_name, description, client, snapshot)
  select p_id, v_user, 'content',
         left(coalesce(nullif(btrim(p.full_name), ''), nullif(btrim(p.email), ''), 'No name'), 120),
         v_reason || case when v_details = '' then '' else E'\n' || v_details end,
         jsonb_build_object('app', left(coalesce(p_app, ''), 40)),
         jsonb_build_object(
           'captured_at', now(),
           'auth', jsonb_build_object('email', p.email),
           'reported', jsonb_strip_nulls(v_reported))
    from public.profiles p
   where p.id = v_user
  returning * into v_row;
  if v_row.id is null then
    raise exception 'no_profile';
  end if;

  return query select v_row.id, v_row.ticket_no;
end;
$function$;

-- 3. Joining with a code counts wrong codes, like looking one up ------------------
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

-- 4. Exhibit notes push at most 6 times in 10 minutes -----------------------------
CREATE OR REPLACE FUNCTION private.push_new_notifications()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'private', 'public'
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION private.log_pushes(p_all uuid[], p_queued uuid[])
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  insert into public.notification_log
    (at, channel, type, status, person, email, title, body, detail,
     user_id, announcement_id, source, source_id)
  select l.at, 'push', l.type,
         case when q.queued then 'sending' else 'skipped' end,
         l.person, l.email, l.title, l.body,
         case when q.queued then null
              when not exists (select 1 from private.push_config c where c.enabled)
                then 'Pushes are paused (private.push_config)'
              when not exists (select 1 from public.device_tokens t where t.user_id = l.user_id)
                then 'No phone signed in to the app'
              when p.notifications_enabled is false
                then 'Push notifications are off in their Profile'
              else 'This notice has a limit on how often it pushes'
         end,
         l.user_id, l.announcement_id, l.source, l.source_id
    from public.notification_log l
    left join public.profiles p on p.id = l.user_id
    cross join lateral (
      select l.source_id = any (coalesce(p_queued, '{}')::text[]) as queued) q
   where l.source = 'notifications' and l.channel = 'bell'
     and l.source_id = any (p_all::text[]);
$function$;

-- 5. A Team photo has to be one of ours -------------------------------------------
CREATE OR REPLACE FUNCTION private.team_photo_ok(p_url text, p_folder text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select p_url is null
      or p_url ~ '^/team/[A-Za-z0-9._-]+$'
      or (p_folder is null and starts_with(p_url, 'https://dgrskmykbkvphnaasfzl.supabase.co/storage/v1/object/public/team_photos/'))
      or (p_folder is not null and starts_with(p_url, 'https://dgrskmykbkvphnaasfzl.supabase.co/storage/v1/object/public/team_photos/' || p_folder || '/'));
$function$;

-- 6. Who can call what -----------------------------------------------------------------
-- create or replace keeps the grants, so this only repeats the two that matter.
revoke all on function public.resolve_schedule_conflicts(boolean) from public, anon, authenticated;
revoke all on function public.delete_my_account(boolean) from public, anon;
grant execute on function public.delete_my_account(boolean) to authenticated;

notify pgrst, 'reload schema';
commit;

-- Check, any time. All five should be true:
--   select
--     pg_get_functiondef('public.delete_my_account(boolean)'::regprocedure) like '%one_time_emails%' as clears_send_records,
--     pg_get_functiondef('public.notify_team_leave()'::regprocedure) like '%from auth.users u%' as deletes_on_a_team,
--     pg_get_functiondef('public.fetch_my_project(uuid)'::regprocedure) not like '%p.email%' as names_only,
--     pg_get_functiondef('public.update_my_registration(uuid,jsonb,text,text,text,uuid)'::regprocedure) like '%too_many_tries%' as code_limit,
--     not has_function_privilege('authenticated', 'public.resolve_schedule_conflicts(boolean)', 'execute') as resolver_closed;
