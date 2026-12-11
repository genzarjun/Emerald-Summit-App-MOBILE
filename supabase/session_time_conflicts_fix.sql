-- Track time changes: warn the editor and tell the people it affects.
--
-- Both track editors (website and app) call these two functions when someone
-- changes a track's start or end time:
--   1. session_time_conflicts(id, start, end) before saving, to warn the editor
--      how many people the new time would clash for.
--   2. notify_session_time_conflicts(id) after saving, to give each of those
--      people a personal "Schedule change" announcement.
-- session_participation_setup.sql defined them, but they were missing from the
-- live database (found Dec 10, 2026), so both editors got an error, skipped the
-- warning and told nobody. This defines them again, matching how
-- resolve_schedule_conflicts (schedule_conflict_resolver.sql) judges overlaps:
--   - The people on a track are its registrants (any type) and the people who
--     manage it (session_volunteers). Their other commitments are their other
--     registrations and the other tracks they manage.
--   - Times go through schedule_time(), so a blank or odd time is skipped
--     instead of raising. Back-to-back tracks (one ends as the other starts)
--     do not clash.
--   - Only admins and the track's discipline editors get results (the same
--     check as the sessions update policy); anyone else gets no rows, and the
--     notify call is refused.
-- Safe to re-run. Run after schedule_conflict_resolver.sql.

create or replace function public.session_time_conflicts(
  p_session_id uuid, p_start text, p_end text)
returns table (user_id uuid, full_name text, other_title text, other_time text)
language sql stable security definer set search_path = public as $$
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
   order by pe.user_id, public.schedule_time(s2.start_time), s2.id;
$$;

revoke all on function public.session_time_conflicts(uuid, text, text) from public, anon;
grant execute on function public.session_time_conflicts(uuid, text, text) to authenticated;

create or replace function public.notify_session_time_conflicts(p_session_id uuid)
returns int
language plpgsql security definer set search_path = public as $$
declare
  v_sess  public.sessions%rowtype;
  r       record;
  v_count int := 0;
begin
  select * into v_sess from public.sessions where id = p_session_id;
  if not found then
    raise exception 'Track not found';
  end if;
  if not (public.is_admin() or public.can_manage_discipline(v_sess.discipline_id)) then
    raise exception 'Not authorized';
  end if;

  for r in
    select * from public.session_time_conflicts(
      p_session_id, v_sess.start_time, v_sess.end_time)
  loop
    insert into public.announcements
      (title, body, author, audience, pinned, discipline_id, created_by,
       target_user_id, session_id)
    values (
      'Schedule change',
      format('The time of "%s" changed to %s, so it now overlaps with "%s" '
             || '(%s), which is also on your day. Take one of them off your '
             || 'day, and add another track that fits from the Explore tab.',
             v_sess.title,
             public.schedule_time_label(v_sess.start_time, v_sess.end_time),
             r.other_title, r.other_time),
      'Emerald Summit', 'Personal', false, v_sess.discipline_id, auth.uid(),
      r.user_id, p_session_id);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

revoke all on function public.notify_session_time_conflicts(uuid) from public, anon;
grant execute on function public.notify_session_time_conflicts(uuid) to authenticated;
