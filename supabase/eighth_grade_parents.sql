-- Keeps an 8th grader's parent details out of bug reports.
-- 8th grade participants give a parent or guardian's name, mobile number and
-- email at sign-up (profiles.details parent_name, parent_phone, parent_email).
-- A bug report copies the sender's details and is emailed, so those three are
-- left out like the sender's own number, school and grade. Same function as
-- bug_report_snapshot_fix.sql otherwise. Safe to re-run.
-- Run it before the website or an app build that asks for them goes out.

create or replace function private.bug_report_snapshot(p_user uuid)
returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'captured_at', now(),
    'auth', (
      select jsonb_build_object(
        'email', u.email,
        'created_at', u.created_at,
        'last_sign_in_at', u.last_sign_in_at,
        'email_confirmed_at', u.email_confirmed_at,
        'providers', u.raw_app_meta_data -> 'providers')
        from auth.users u where u.id = p_user),
    'profile', (
      select (to_jsonb(p) - 'details')
             || jsonb_build_object('details', coalesce(p.details, '{}'::jsonb)
                    - array['phone', 'student_id', 'school', 'grade', 'emergency_contact', 'emergency_phone',
                            'parent_name', 'parent_phone', 'parent_email'])
        from public.profiles p where p.id = p_user),
    'registrations', coalesce((
      select jsonb_agg(
               (to_jsonb(r) - 'user_id')
               || jsonb_build_object(
                    'session', jsonb_build_object(
                      'title', s.title, 'discipline_id', s.discipline_id,
                      'room', s.room, 'start_time', s.start_time, 'end_time', s.end_time,
                      'capacity', s.capacity),
                    'team', (
                      select (to_jsonb(t) - 'code')
                             || jsonb_build_object('members', (
                                  select count(*) from public.registrations m where m.team_id = t.id))
                        from public.teams t where t.id = r.team_id))
               order by s.start_time, s.title)
        from public.registrations r
        join public.sessions s on s.id = r.session_id
       where r.user_id = p_user), '[]'::jsonb),
    'managing', coalesce((
      select jsonb_agg(
               (to_jsonb(v) - 'user_id')
               || jsonb_build_object('session', jsonb_build_object(
                    'title', s.title, 'room', s.room, 'start_time', s.start_time, 'end_time', s.end_time))
               order by s.start_time)
        from public.session_volunteers v
        join public.sessions s on s.id = v.session_id
       where v.user_id = p_user), '[]'::jsonb),
    'removed_from', coalesce((
      select jsonb_agg((to_jsonb(x) - 'user_id') || jsonb_build_object('session_title', s.title)
                       order by x.removed_at desc)
        from public.session_removals x
        join public.sessions s on s.id = x.session_id
       where x.user_id = p_user), '[]'::jsonb),
    'checkin', (
      select to_jsonb(c) - 'attendee_id' from public.summit_checkins c where c.attendee_id = p_user),
    'allowlist', coalesce((
      select jsonb_agg(to_jsonb(a) - 'email')
        from public.role_allowlist a
       where lower(a.email) = lower((select email from auth.users where id = p_user))), '[]'::jsonb),
    'recent_notifications', coalesce((
      select jsonb_agg(jsonb_build_object(
               'kind', n.kind, 'title', n.title, 'body', left(n.body, 300),
               'session_id', n.session_id, 'announcement_id', n.announcement_id,
               'created_at', n.created_at, 'read_at', n.read_at)
               order by n.created_at desc)
        from (select * from public.notifications
               where user_id = p_user order by created_at desc limit 10) n), '[]'::jsonb),
    'recent_volunteer_hours', coalesce((
      select jsonb_agg(to_jsonb(h) - 'user_id')
        from (select * from public.volunteer_hour_logs
               where user_id = p_user order by created_at desc limit 10) h), '[]'::jsonb),
    'summit_settings', (select to_jsonb(ss) from public.summit_settings ss limit 1),
    'earlier_reports', (select count(*) from public.bug_reports b where b.user_id = p_user)
  );
$$;
