-- Admins edit an expert's bio and photo (website Expert verification, Dec 18, 2026).
--
-- Verifying is the last step before an expert's face and bio go public on the
-- Lineup page and track pages (public_experts_verified_only.sql). Experts write
-- those themselves, so an admin may need to fix a bio or swap a photo first.
-- Profiles rows are writable only by their owner, and each person writes only
-- their own expert_photos folder, so admins need both of these:
--
--   1. admin_edit_expert_profile(user, bio, photo_url): admins only, experts
--      only. Sets details.bio and details.photo_url and nothing else. An empty
--      value removes the key. The photo must be in that expert's own
--      expert_photos folder, the only place the public lists read photos from.
--   2. Storage policies so an admin can upload into, list and clean up any
--      folder of the expert_photos bucket (experts keep their own-folder ones).
--
-- Works on verified experts too, so a bio can still be fixed after it is live.
-- The expert is not notified. Their next save on Edit profile replaces it.
--
-- Run after expert_beamentor.sql. Safe to re-run. Run in the SQL editor or with
-- `supabase db query --linked -f supabase/admin_edit_expert_profile.sql`.
-- To undo: drop the function and the four "Admin ... expert_photos" policies.

-- 1. The edit ------------------------------------------------------------------
create or replace function public.admin_edit_expert_profile(p_user_id uuid,
                                                            p_bio text,
                                                            p_photo_url text)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_row   public.profiles%rowtype;
  v_bio   text := nullif(btrim(coalesce(p_bio, '')), '');
  v_photo text := nullif(btrim(coalesce(p_photo_url, '')), '');
  v_details jsonb;
begin
  if not public.is_admin() then
    raise exception 'Only admins can edit experts';
  end if;
  if v_bio is not null and length(v_bio) > 2000 then
    raise exception 'bio_too_long';
  end if;
  if v_photo is not null
     and v_photo not like '%/storage/v1/object/public/expert_photos/' || p_user_id::text || '/%' then
    raise exception 'photo_not_in_expert_folder';
  end if;

  select * into v_row from public.profiles where id = p_user_id for update;
  if not found or v_row.role <> 'expert' then
    return 'not_expert';
  end if;

  v_details := coalesce(v_row.details, '{}'::jsonb) - 'bio' - 'photo_url';
  if v_bio is not null then
    v_details := v_details || jsonb_build_object('bio', v_bio);
  end if;
  if v_photo is not null then
    v_details := v_details || jsonb_build_object('photo_url', v_photo);
  end if;

  update public.profiles set details = v_details where id = p_user_id;
  return 'ok';
end;
$$;

revoke all on function public.admin_edit_expert_profile(uuid, text, text) from public, anon;
grant execute on function public.admin_edit_expert_profile(uuid, text, text) to authenticated;

-- 2. Admins write any expert_photos folder -----------------------------------------
drop policy if exists "Admin write expert_photos" on storage.objects;
create policy "Admin write expert_photos"
  on storage.objects for insert to authenticated
  with check (bucket_id = 'expert_photos' and (select public.is_admin()));

drop policy if exists "Admin update expert_photos" on storage.objects;
create policy "Admin update expert_photos"
  on storage.objects for update to authenticated
  using (bucket_id = 'expert_photos' and (select public.is_admin()));

drop policy if exists "Admin delete expert_photos" on storage.objects;
create policy "Admin delete expert_photos"
  on storage.objects for delete to authenticated
  using (bucket_id = 'expert_photos' and (select public.is_admin()));

drop policy if exists "Admin read expert_photos" on storage.objects;
create policy "Admin read expert_photos"
  on storage.objects for select to authenticated
  using (bucket_id = 'expert_photos' and (select public.is_admin()));
