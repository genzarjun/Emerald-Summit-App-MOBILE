-- Emerald Summit — BeAMentor clearance is its own tick (Dec 20, 2026)
--
-- Run after expert_beamentor.sql and activity_log_setup.sql. Safe to re-run.
--
-- Until now one Verify press in Expert verification did two jobs. From here
-- on an organizer checks two things, separately:
--
--   Verify             the expert's profile and details look legit. Same
--                      column as before (beamentor_verified_at, the name is
--                      historical), so it still puts them on the track,
--                      discipline and Experts pages. The notice they get now
--                      says their profile is verified, and that this is NOT
--                      their BeAMentor clearance.
--   BeAMentor cleared  a tick for the organizers' own tracking: BeAMentor
--                      shows EHS in the expert's My Activities. It can be
--                      ticked and unticked, sends no notice and changes
--                      nothing the expert sees.
--                      (beamentor_cleared_at, beamentor_cleared_by)
--
-- Experts verified before this file were checked on BeAMentor too (that was
-- the old rule), so the first run ticks BeAMentor cleared for them. A re-run
-- does not tick anyone again.

-- 1. Columns, and the one-time tick for experts verified the old way ------------
do $$
begin
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'profiles'
                    and column_name = 'beamentor_cleared_at') then
    alter table public.profiles
      add column beamentor_cleared_at timestamptz,
      add column beamentor_cleared_by uuid references auth.users(id) on delete set null;

    perform set_config('app.expert_review', 'on', true);
    update public.profiles
       set beamentor_cleared_at = beamentor_verified_at,
           beamentor_cleared_by = beamentor_verified_by
     where role = 'expert' and beamentor_verified_at is not null;
    perform set_config('app.expert_review', '', true);
  end if;
end;
$$;

-- 2. Nobody sets these on their own profile (expert_beamentor.sql §2, plus the
--    two new columns) ------------------------------------------------------------
create or replace function public.profiles_guard_beamentor()
returns trigger language plpgsql as $$
begin
  if coalesce(current_setting('app.expert_review', true), '') <> 'on' then
    if tg_op = 'INSERT' then
      new.beamentor_submitted_at := null;
      new.beamentor_verified_at  := null;
      new.beamentor_verified_by  := null;
      new.beamentor_cleared_at   := null;
      new.beamentor_cleared_by   := null;
    else
      new.beamentor_submitted_at := old.beamentor_submitted_at;
      new.beamentor_verified_at  := old.beamentor_verified_at;
      new.beamentor_verified_by  := old.beamentor_verified_by;
      new.beamentor_cleared_at   := old.beamentor_cleared_at;
      new.beamentor_cleared_by   := old.beamentor_cleared_by;
    end if;
  end if;
  -- Someone who stops being an expert starts over if they come back.
  if new.role is distinct from 'expert' then
    new.beamentor_submitted_at := null;
    new.beamentor_verified_at  := null;
    new.beamentor_verified_by  := null;
    new.beamentor_cleared_at   := null;
    new.beamentor_cleared_by   := null;
  end if;
  return new;
end;
$$;

-- 3. review_expert: Verify (the profile) or Decline -------------------------------
-- Same as expert_beamentor.sql §4; only the notice's words change.
create or replace function public.review_expert(p_user_id uuid,
                                                p_approve boolean)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_row public.profiles%rowtype;
begin
  if not public.is_admin() then
    raise exception 'Only admins can review experts';
  end if;
  select * into v_row from public.profiles where id = p_user_id for update;
  if not found or v_row.role <> 'expert'
     or v_row.expert_status not in ('pending', 'approved')
     or v_row.beamentor_verified_at is not null then
    return 'not_pending';
  end if;

  perform set_config('app.expert_review', 'on', true);
  if p_approve then
    update public.profiles
       set expert_status = 'approved',
           beamentor_verified_at = now(),
           beamentor_verified_by = auth.uid()
     where id = p_user_id;
    insert into public.announcements
      (title, body, author, audience, pinned, discipline_id, created_by,
       target_user_id)
    values ('Your expert profile is verified',
            'A Summit organizer checked your expert profile and details. '
            || 'Students can now see your profile on the Experts page and on '
            || 'your track and discipline pages. This does not verify your '
            || 'BeAMentor clearance: that comes from BeAMentor, where EHS shows '
            || 'in My Activities once you are cleared.',
            'Emerald Summit', 'Personal', false, null, auth.uid(), p_user_id);
  else
    -- The role change moves any expert sign-ups to spectating.
    update public.profiles
       set role = 'participant', expert_status = 'declined',
           expert_requested_at = null
     where id = p_user_id;
  end if;
  perform set_config('app.expert_review', '', true);

  return case when p_approve then 'approved' else 'declined' end;
end;
$$;

grant execute on function public.review_expert(uuid, boolean) to authenticated;

-- 4. The BeAMentor cleared tick ----------------------------------------------------
-- Admins only. 'ok', or 'not_expert' when the account is no longer an expert.
-- No notice: it is only for the organizers. Logged in the activity log.
create or replace function public.set_beamentor_cleared(p_user_id uuid,
                                                        p_cleared boolean)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_row public.profiles%rowtype;
begin
  if not public.is_admin() then
    raise exception 'Only admins can mark BeAMentor clearance';
  end if;
  select * into v_row from public.profiles where id = p_user_id for update;
  if not found or v_row.role <> 'expert'
     or v_row.expert_status not in ('pending', 'approved') then
    return 'not_expert';
  end if;
  if (v_row.beamentor_cleared_at is not null) = p_cleared then
    return 'ok';
  end if;

  perform set_config('app.expert_review', 'on', true);
  update public.profiles
     set beamentor_cleared_at = case when p_cleared then now() end,
         beamentor_cleared_by = case when p_cleared then auth.uid() end
   where id = p_user_id;
  perform set_config('app.expert_review', '', true);

  perform public.log_activity(
    case when p_cleared then 'beamentor_cleared' else 'beamentor_uncleared' end,
    p_user_id, null, '{}'::jsonb);
  return 'ok';
end;
$$;

revoke all on function public.set_beamentor_cleared(uuid, boolean) from public, anon;
grant execute on function public.set_beamentor_cleared(uuid, boolean) to authenticated;

-- 5. The admin dashboard, now with the BeAMentor cleared tick ----------------------
-- Two more columns at the end, so the return type changes: drop, then create.
drop function if exists public.fetch_expert_dashboard();
create function public.fetch_expert_dashboard()
returns table (
  user_id uuid,
  full_name text,
  email text,
  details jsonb,
  onboarded boolean,
  requested_at timestamptz,
  beamentor_submitted_at timestamptz,
  beamentor_verified_at timestamptz,
  verified_by_name text,
  beamentor_cleared_at timestamptz,
  cleared_by_name text
) language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can see the expert dashboard';
  end if;
  return query
    select p.id, p.full_name, p.email, coalesce(p.details, '{}'::jsonb),
           coalesce(p.onboarded, false), p.expert_requested_at,
           p.beamentor_submitted_at, p.beamentor_verified_at, v.full_name,
           p.beamentor_cleared_at, c.full_name
      from public.profiles p
      left join public.profiles v on v.id = p.beamentor_verified_by
      left join public.profiles c on c.id = p.beamentor_cleared_by
     where p.role = 'expert' and p.expert_status in ('pending', 'approved')
       -- Only experts in the app: they ticked BeAMentor (or were verified).
       and (p.beamentor_submitted_at is not null or p.beamentor_verified_at is not null)
     order by coalesce(p.beamentor_submitted_at, p.expert_requested_at) desc nulls last;
end;
$$;

revoke all on function public.fetch_expert_dashboard() from public, anon;
grant execute on function public.fetch_expert_dashboard() to authenticated;
