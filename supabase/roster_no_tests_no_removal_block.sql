-- Emerald Summit — rosters leave out test accounts; removing someone no
-- longer blocks them
-- Run in the Supabase dashboard AFTER roster_profile_details.sql and
-- session_participant_removal.sql. Safe to re-run.
--
--   * fetch_session_roster leaves out every account on public.test_accounts
--     (matched on the sign-in email in auth.users, as summit_metrics does), so
--     test accounts never show up in a track's participants, spectators or
--     experts.
--   * Removing someone from a track still deletes their registration and
--     sends them a notice, but no longer keeps them on a "Removed" list or
--     stops them signing up again: the registrations_block_removed trigger is
--     dropped, remove_session_registration stops writing session_removals, and
--     the existing rows are cleared. fetch_session_removals and
--     allow_back_to_session stay (the website shows its Remove buttons only
--     once fetch_session_removals exists); they now always see an empty list.

-- 1. Rosters without test accounts ---------------------------------------------
create or replace function public.fetch_session_roster(p_session_id uuid)
returns table (user_id uuid, full_name text, email text, attended boolean,
               attended_at timestamptz, participation_type text, answers jsonb,
               project_mode text, project_name text, team_id uuid,
               team_code text, is_team_owner boolean, role text, details jsonb)
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.is_assigned_to_session(p_session_id)
          or public.is_admin()
          or public.can_manage_discipline(
               (select discipline_id from public.sessions
                 where id = p_session_id))) then
    raise exception 'Not authorized for this session roster';
  end if;
  return query
    select p.id, p.full_name, p.email, r.attended, r.attended_at,
           r.participation_type, r.answers,
           r.project_mode, coalesce(t.project_name, r.project_name),
           t.id, t.code, coalesce(t.owner_id = r.user_id, false),
           p.role, coalesce(p.details, '{}'::jsonb)
      from public.registrations r
      join public.profiles p on p.id = r.user_id
      left join public.teams t on t.id = r.team_id
     where r.session_id = p_session_id
       and not exists (
         select 1
           from auth.users u
           join public.test_accounts ta on ta.email = lower(u.email)
          where u.id = r.user_id)
     order by p.full_name;
end;
$$;

grant execute on function public.fetch_session_roster(uuid) to authenticated;

-- 2. Removed people may sign up again ------------------------------------------
drop trigger if exists registrations_block_removed on public.registrations;
drop function if exists public.block_removed_registration();

-- 3. remove_session_registration without the block -----------------------------
--   returns { "outcome": "removed" | "not_registered" | "cannot_remove_self" }
create or replace function public.remove_session_registration(
  p_session_id uuid, p_user_id uuid)
returns jsonb
language plpgsql security definer set search_path = public as $$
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
    'Removed from a session',
    format('An organizer removed you from "%s", so it''s no longer on your '
           || 'schedule. If you think this was a mistake, contact the Summit '
           || 'team.', v_sess.title),
    'Emerald Summit', 'Personal', false, v_sess.discipline_id, v_uid,
    p_user_id);

  return jsonb_build_object('outcome', 'removed');
end;
$$;

grant execute on function public.remove_session_registration(uuid, uuid) to authenticated;

-- 4. Nobody is blocked any more -------------------------------------------------
delete from public.session_removals;
