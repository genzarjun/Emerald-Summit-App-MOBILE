-- Public expert cards: verified experts only (website checkup, Dec 5, 2026).
--
-- Ticking the BeAMentor box sets expert_status = 'approved' at once
-- (expert_beamentor.sql), so an account could pick a track and appear on the
-- public Lineup page and track pages, with a name, bio and photo it wrote
-- itself, before any organizer looked at it. These two functions are callable
-- signed out (anon), so anyone visiting the site saw them.
--
-- Changes, both functions, nothing else:
--   1. Only experts an organizer has verified (beamentor_verified_at set) are
--      listed. Verifying an expert in Expert verification makes them appear.
--      Registering is unchanged: unverified experts can still pick tracks
--      (register_for_session only checks expert_status); they just do not show
--      publicly yet. Organizers still see them in track rosters.
--   2. photo_url comes back only when it is in that expert's own folder of the
--      expert_photos bucket. The website already ignores any other address.
--
-- When written, no expert serving in a track was unverified and both stored
-- photos were in their owners' folders, so nothing visible changes today.
--
-- Same return shape as expert_public_profiles.sql (which this replaces); the
-- website and app need no change. Run on the shared project Dec 5, 2026. Run in the SQL editor or with
-- `supabase db query --linked -f supabase/public_experts_verified_only.sql`.
-- Safe to re-run. To undo, re-run expert_public_profiles.sql.

drop function if exists public.session_expert_profiles(uuid);
create function public.session_expert_profiles(p_session_id uuid)
returns table (
  id uuid,
  name text,
  photo_url text,
  title text,
  company text,
  expertise text,
  bio text,
  linkedin_url text,
  tracks jsonb
)
language sql stable security definer set search_path = public as $$
  select p.id,
         btrim(p.full_name),
         -- Only a photo in this expert's own expert_photos folder; details is
         -- writable by its owner, so anything else (an outside image) is dropped.
         case when p.details->>'photo_url' like '%/storage/v1/object/public/expert_photos/' || p.id::text || '/%'
              then btrim(p.details->>'photo_url')
         end,
         nullif(btrim(coalesce(p.details->>'title', '')), ''),
         nullif(btrim(coalesce(p.details->>'company', '')), ''),
         nullif(btrim(coalesce(p.details->>'expertise', '')), ''),
         nullif(btrim(coalesce(p.details->>'bio', '')), ''),
         case when p.details->>'linkedin_visible' = 'yes'
              then nullif(btrim(coalesce(p.details->>'linkedin_url', '')), '')
         end,
         (select jsonb_agg(jsonb_build_object('id', s.id, 'title', s.title, 'discipline', s.discipline_id)
                           order by s.start_time, s.title)
            from public.registrations r2
            join public.sessions s on s.id = r2.session_id
           where r2.user_id = p.id and r2.participation_type = 'expert')
    from public.registrations r
    join public.profiles p on p.id = r.user_id
   where r.session_id = p_session_id
     and r.participation_type = 'expert'
     and p.role = 'expert' and p.expert_status = 'approved'
     and p.beamentor_verified_at is not null
     and btrim(coalesce(p.full_name, '')) <> ''
   order by r.created_at;
$$;

revoke all on function public.session_expert_profiles(uuid) from public;
grant execute on function public.session_expert_profiles(uuid) to anon, authenticated;

create or replace function public.public_experts()
returns table (
  id uuid,
  name text,
  photo_url text,
  title text,
  company text,
  expertise text,
  bio text,
  linkedin_url text,
  tracks jsonb
)
language sql stable security definer set search_path = public as $$
  select p.id,
         btrim(p.full_name),
         -- Only a photo in this expert's own expert_photos folder; details is
         -- writable by its owner, so anything else (an outside image) is dropped.
         case when p.details->>'photo_url' like '%/storage/v1/object/public/expert_photos/' || p.id::text || '/%'
              then btrim(p.details->>'photo_url')
         end,
         nullif(btrim(coalesce(p.details->>'title', '')), ''),
         nullif(btrim(coalesce(p.details->>'company', '')), ''),
         nullif(btrim(coalesce(p.details->>'expertise', '')), ''),
         nullif(btrim(coalesce(p.details->>'bio', '')), ''),
         case when p.details->>'linkedin_visible' = 'yes'
              then nullif(btrim(coalesce(p.details->>'linkedin_url', '')), '')
         end,
         jsonb_agg(jsonb_build_object('id', s.id, 'title', s.title, 'discipline', s.discipline_id)
                   order by s.start_time, s.title)
    from public.profiles p
    join public.registrations r on r.user_id = p.id and r.participation_type = 'expert'
    join public.sessions s on s.id = r.session_id
   where p.role = 'expert' and p.expert_status = 'approved'
     and p.beamentor_verified_at is not null
     and btrim(coalesce(p.full_name, '')) <> ''
   group by p.id
   order by lower(btrim(p.full_name));
$$;

revoke all on function public.public_experts() from public;
grant execute on function public.public_experts() to anon, authenticated;
