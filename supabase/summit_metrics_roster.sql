-- Emerald Summit: admin metrics without test accounts, plus names for the roster
-- Run in the Supabase dashboard AFTER summit_metrics.sql, expert_beamentor.sql
-- and test_accounts_setup.sql. Safe to re-run.
--
-- Redefines fetch_summit_metrics() (admins only, as before):
--   * Leaves out every account on public.test_accounts (matched on the
--     sign-in email in auth.users), and their registrations, so test accounts
--     never count toward any metric. 'test_accounts_excluded' says how many
--     onboarded test accounts were left out.
--   * Each person now also carries full_name and email, so organizers can see
--     who signed up for which track (the website's roster). Still no phones.
--   * Each person carries expert_stage: 'verified' or 'not_verified' for an
--     expert in the app (ticked BeAMentor; same rule as
--     fetch_expert_dashboard), else null. The expert tiles count from this,
--     so test experts drop out of them too.
-- Older clients ignore the new keys.

create or replace function public.fetch_summit_metrics()
returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can see summit metrics';
  end if;

  return (
    with test_ids as (
      select u.id
        from auth.users u
        join public.test_accounts t on t.email = lower(u.email)
    )
    select jsonb_build_object(
      'people', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', p.id,
                 'role', p.role,
                 'full_name', p.full_name,
                 'email', p.email,
                 'school', p.details ->> 'school',
                 'grade', p.details ->> 'grade',
                 'expert_stage', case
                   when p.role = 'expert'
                    and p.expert_status in ('pending', 'approved')
                    and p.beamentor_verified_at is not null then 'verified'
                   when p.role = 'expert'
                    and p.expert_status in ('pending', 'approved')
                    and p.beamentor_submitted_at is not null then 'not_verified'
                 end))
          from public.profiles p
         where p.onboarded
           and p.id not in (select id from test_ids)), '[]'::jsonb),
      'registrations', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'user_id', r.user_id,
                 'session_id', r.session_id,
                 'discipline_id', s.discipline_id,
                 'discipline_name', d.name,
                 'participation_type', r.participation_type))
          from public.registrations r
          join public.sessions s on s.id = r.session_id
          join public.disciplines d on d.id = s.discipline_id
         where r.user_id not in (select id from test_ids)), '[]'::jsonb),
      'test_accounts_excluded', (
        select count(*) from public.profiles p
         where p.onboarded and p.id in (select id from test_ids))
    )
  );
end;
$$;

revoke all on function public.fetch_summit_metrics() from public, anon;
grant execute on function public.fetch_summit_metrics() to authenticated;
