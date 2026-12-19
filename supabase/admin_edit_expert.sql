-- Admins edit everything on an expert's profile (website Expert verification, Dec 19, 2026).
--
-- Replaces admin_edit_expert_profile (bio and photo only, admin_edit_expert_profile.sql,
-- run Dec 18, 2026; nothing else called it). Admins can now fix every field an
-- expert fills in before verifying them: name, photo, job title, company, area of
-- expertise, bio, mobile number and the LinkedIn choice and link.
--
--   admin_edit_expert(user, full_name, details): admins only, expert accounts
--   only. `details` may hold only these keys: title, company, expertise, bio,
--   phone, photo_url, linkedin_visible, linkedin_url. Each key given is set
--   (an empty value removes it); keys not given are left alone, and so is
--   everything else on the profile. The name cannot be blank. The photo must be
--   in that expert's own expert_photos folder, linkedin_visible is yes or no,
--   and a LinkedIn link must be a linkedin.com address. Returns 'ok', or
--   'not_expert' when the account is no longer an expert.
--
-- The storage policies from admin_edit_expert_profile.sql (admins write any
-- expert_photos folder) stay. The expert is not notified; their next save on
-- Edit profile replaces the admin's edit. The email is not editable: it is the
-- sign-in email (enforce_role_allowlist pins it).
--
-- Run after admin_edit_expert_profile.sql. Safe to re-run. Run in the SQL editor or with
-- `supabase db query --linked -f supabase/admin_edit_expert.sql`.
-- To undo: drop admin_edit_expert and re-run admin_edit_expert_profile.sql.

drop function if exists public.admin_edit_expert_profile(uuid, text, text);

create or replace function public.admin_edit_expert(p_user_id uuid,
                                                    p_full_name text,
                                                    p_details jsonb)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_row     public.profiles%rowtype;
  v_name    text := btrim(coalesce(p_full_name, ''));
  v_in      jsonb := coalesce(p_details, '{}'::jsonb);
  v_allowed text[] := array['title', 'company', 'expertise', 'bio', 'phone',
                            'photo_url', 'linkedin_visible', 'linkedin_url'];
  v_details jsonb;
  v_key     text;
  v_value   text;
begin
  if not public.is_admin() then
    raise exception 'Only admins can edit experts';
  end if;
  if jsonb_typeof(v_in) <> 'object' then
    raise exception 'details_not_an_object';
  end if;
  if v_name = '' then
    raise exception 'name_required';
  end if;
  if length(v_name) > 200 then
    raise exception 'name_too_long';
  end if;

  select * into v_row from public.profiles where id = p_user_id for update;
  if not found or v_row.role <> 'expert' then
    return 'not_expert';
  end if;

  v_details := coalesce(v_row.details, '{}'::jsonb);
  for v_key in select jsonb_object_keys(v_in) loop
    if not (v_key = any (v_allowed)) then
      raise exception 'field_not_editable: %', v_key;
    end if;
    v_value := nullif(btrim(coalesce(v_in->>v_key, '')), '');
    if v_value is not null and length(v_value) > 2000 then
      raise exception 'too_long: %', v_key;
    end if;
    if v_key = 'photo_url' and v_value is not null
       and v_value not like '%/storage/v1/object/public/expert_photos/' || p_user_id::text || '/%' then
      raise exception 'photo_not_in_expert_folder';
    end if;
    if v_key = 'linkedin_visible' and v_value is not null and v_value not in ('yes', 'no') then
      raise exception 'linkedin_visible_must_be_yes_or_no';
    end if;
    if v_key = 'linkedin_url' and v_value is not null
       and v_value !~* '^https://([a-z0-9-]+\.)*linkedin\.com/' then
      raise exception 'linkedin_url_not_linkedin';
    end if;
    v_details := v_details - v_key;
    if v_value is not null then
      v_details := v_details || jsonb_build_object(v_key, v_value);
    end if;
  end loop;

  update public.profiles
     set full_name = v_name,
         details = v_details
   where id = p_user_id;
  return 'ok';
end;
$$;

revoke all on function public.admin_edit_expert(uuid, text, jsonb) from public, anon;
grant execute on function public.admin_edit_expert(uuid, text, jsonb) to authenticated;
