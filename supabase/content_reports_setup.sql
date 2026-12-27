-- Emerald Summit — reporting a profile, a team project or a person
-- Run AFTER bug_reports_setup.sql, teams_ownership_setup.sql,
-- team_accounts.sql and public_experts_verified_only.sql. Safe to re-run.
--
-- Google Play asks apps that show what people write to let anyone report the
-- content and the person who wrote it. Report sits on expert cards, Summit
-- Team cards and a participant's own team project. A report is one more kind
-- of ticket in bug_reports ('content'), so it shares the ticket numbers, the
-- email to the team (bug-report-email) and open / resolved.
--
-- The server copies what was reported at that moment (`snapshot.reported`),
-- so the client can't make it up and later edits don't hide it. None of the
-- reporter's schedule or notifications is attached, unlike a bug report, and
-- the copy holds only what the reporter could already see: they can read
-- their own tickets.
--
-- Nobody is told they were reported.

alter table public.bug_reports drop constraint if exists bug_reports_kind_check;
alter table public.bug_reports add constraint bug_reports_kind_check
  check (kind in ('bug', 'feedback', 'content'));

-- p_target / p_target_id:
--   'expert'       an approved expert's profile id
--   'team_member'  a Summit Team member's id (team_members.id)
--   'project'      a track's id: the caller's own team project there.
--                  p_person picks one teammate; empty means the project.
create or replace function public.submit_content_report(
  p_id        uuid,
  p_target    text,
  p_target_id text,
  p_reason    text,
  p_details   text default '',
  p_person    uuid default null,
  p_app       text default ''
)
returns table (id uuid, ticket_no bigint)
language plpgsql security definer set search_path = public as $$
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

  if p_target = 'expert' then
    select jsonb_build_object(
             'type', 'Expert profile', 'user_id', p.id, 'name', btrim(p.full_name),
             'title', p.details->>'title', 'company', p.details->>'company',
             'expertise', p.details->>'expertise', 'bio', p.details->>'bio',
             'photo_url', case when p.details->>'photo_url'
                                 like '%/storage/v1/object/public/expert_photos/' || p.id::text || '/%'
                               then p.details->>'photo_url' end,
             'linkedin_url', case when p.details->>'linkedin_visible' = 'yes'
                                  then p.details->>'linkedin_url' end),
           p.id
      into v_reported, v_owner
      from public.profiles p
     where p.id = v_uuid and p.role = 'expert' and p.expert_status = 'approved';

  elsif p_target = 'team_member' then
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
        select coalesce(nullif(btrim(p.full_name), ''), p.email) into v_name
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
                     'name', coalesce(nullif(btrim(p.full_name), ''), p.email),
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
$$;

revoke all on function public.submit_content_report(uuid, text, text, text, text, uuid, text) from public, anon;
grant execute on function public.submit_content_report(uuid, text, text, text, text, uuid, text) to authenticated;
