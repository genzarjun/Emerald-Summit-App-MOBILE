-- Team profiles in the database, linked to accounts (website, Dec 19, 2026).
--
-- The Team page (and the Team tab on discipline pages) used to read a list
-- written into the website's code (src/models/team.ts). This moves it into
-- public.team_members so:
--   * admins edit every field of any Team profile (name, role title, section,
--     listed first, photo, bio, the disciplines and tracks they lead), add
--     people and remove them, from the website's Team profiles page;
--   * admins link a Team profile to the person's account;
--   * a linked member edits their own bio and photo from Edit profile. Only
--     admins set role titles, sections and disciplines, so nobody can give
--     themselves a lead title.
--
-- Nobody reads or writes the table directly; everything goes through the
-- functions below. The public list leaves out which account is linked.
--
-- Photos: the existing headshots stay where they are (/team/<name>.jpg on the
-- website). New ones go in the public team_photos bucket: a member's own in
-- team_photos/<user id>/, an admin's upload for someone in
-- team_photos/members/<team id>/.
--
-- affiliations are the website's Team link keys (TEAM_TARGETS in
-- src/models/teamLinks.ts, e.g. 'engineering-exhibits', 'biosphere'); the
-- website ignores keys it does not know.
--
-- Run after step 81. Safe to re-run: the seed adds only profiles that are not
-- there yet and never overwrites an edit.

-- 1. Table ----------------------------------------------------------------------
create table if not exists public.team_members (
  id            text primary key check (id ~ '^[a-z0-9][a-z0-9-]{0,79}$'),
  name          text not null check (btrim(name) <> '' and length(name) <= 200),
  role          text not null default '' check (length(role) <= 300),
  section       text not null check (section in ('organizers', 'developers', 'ambassadors', 'eaf', 'parents')),
  leads_section boolean not null default false,
  photo_url     text check (photo_url is null or length(photo_url) <= 1000),
  bio           text not null default '' check (length(bio) <= 2000),
  affiliations  text[] not null default '{}',
  user_id       uuid unique references public.profiles(id) on delete set null,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

alter table public.team_members enable row level security;
revoke all on public.team_members from public, anon, authenticated;

-- 2. Seed: the Team as it was on the website on Dec 19, 2026 ----------------------
insert into public.team_members (id, name, role, section, leads_section, photo_url, bio, affiliations)
values
  ('deep-shah', 'Deep Shah', 'Ambassador Lead; Engineering Exhibits Track Lead', 'ambassadors', true, '/team/deep-shah.jpg', 'The track I am leading for the Summit is the Engineering Exhibits track, where students show their creations to a panel of judges. As an 11th grader who enjoys sports, I want students to build projects that solve any kind of problem. Golf is my hobby, and I''m planning to build a robot that helps people improve their game.', array['engineering-exhibits']::text[]),
  ('yusuf-othman', 'Yusuf Othman', 'Health Sciences Track Lead', 'ambassadors', false, null, 'Hello everyone! My name is Yusuf Othman, and I am one of the two track leads for the Health Sciences Track at Emerald Summit ''27. I am currently a 10th grader at Emerald High. I love playing soccer, and I also swim!', array['health-sciences']::text[]),
  ('rishi-krishnan', 'Rishi Krishnan', 'Engineering Exhibits & CADathon Track Lead', 'ambassadors', false, '/team/rishi-krishnan.jpg', 'I am in 11th grade, and I am leading the Engineering Exhibits and CADathon tracks for the Summit. Some of my hobbies include playing piano and chess. Within engineering, I am passionate about Computer-Aided Design, sustainability, and product design. One fun fact about me is that I love the San Francisco 49ers.', array['engineering-exhibits', 'cadathon']::text[]),
  ('theo-chourey', 'Theo Chourey', 'ImagineX Co-Discipline Lead; Art/Lit & Drama Track Lead', 'ambassadors', false, null, 'Hello! My name is Theo Chourey. I''m a junior, a Co-Discipline Lead for ImagineX, and the Track Lead for Art/Lit and Drama. This is my second year working on the Emerald Summit. I''m a big fan of DC Comics, I love history and art, and I spend a lot of my free time reading.', array['imaginex', 'art-literature', 'drama']::text[]),
  ('kashvi-gupta', 'Kashvi Gupta', 'Computer Science Presentations Track Lead', 'ambassadors', false, '/team/kashvi-gupta.jpg', 'Hi, my name is Kashvi and I''m a junior at Emerald High School. For the Emerald Summit, I am leading the computer science presentations track, and I am really excited to see what people will create through my track. Outside the Summit, one of my biggest hobbies is reading, especially fantasy books.', array['computer-science-presentations']::text[]),
  ('salma-othman', 'Salma Othman', 'BioSphere Discipline Lead', 'ambassadors', false, null, 'Hi everyone! My name is Salma, and I am a BioSphere Discipline Lead for Emerald Summit ''27. I''m currently a junior, and I hope to pursue a career in neurology or psychology in the future. In my free time, I enjoy reading, drawing, and spending time with my friends. I''m excited to help organize the Summit and create an engaging experience for all participants!', array['biosphere']::text[]),
  ('prisha-chandra', 'Prisha Chandra', 'Track Lead: AI Playground and Marketing', 'ambassadors', false, '/team/prisha-chandra.jpg', 'Hi, my name is Prisha, and I''m a junior at Emerald High School leading the Marketing Track and the AI Playground Track for Summit 2027! Some of my hobbies are cooking and reading. A fun fact about me is that I''ve been swimming and dancing competitively for years, and now I coach kids in the sports I love!', array['ai-playground', 'marketing']::text[]),
  ('anvitha-logaprabakaran', 'Anvitha Logaprabakaran', 'Genetics Track Lead', 'ambassadors', false, null, 'For the Summit this year, I am one of the leads for the Genetics Track! Some hobbies I have are reading and hanging out with friends. I am in 9th grade, and a fun fact about me is that I play the piano!', array['genetics']::text[]),
  ('aditya-pedapati', 'Aditya Pedapati', 'Psychology & Genetics Track Lead', 'ambassadors', false, null, 'I am leading the Psychology and Genetics tracks. I am currently a freshman, and I play soccer in MLS NEXT. A fun fact about me is that I used to be a top 200 player in Rocket League.', array['psychology', 'genetics']::text[]),
  ('nysha-singhal', 'Nysha Singhal', 'Event Organization Lead', 'organizers', false, null, 'Hi! My name is Nysha, and I''m one of the Event Organization Leads! I''m currently a junior, and I love reading and making art. A fun fact about me is that I can spend hours getting lost in a good book!', array[]::text[]),
  ('arpit-kumar-panda', 'Arpit Kumar Panda', 'CADathon Track Lead', 'ambassadors', false, null, 'Arpit is leading the CADathon track at the Emerald Summit ''27. He is in 11th grade and enjoys playing the cello, including in the school orchestra. A fun fact about him is that he has lived in 4 states!', array['cadathon']::text[]),
  ('sanika-kris', 'Sanika Kris', 'Computer Science Lead; AI Playground Track Lead', 'ambassadors', false, '/team/sanika-kris.jpg', 'Hi! I''m leading the Computer Science track for this year''s Summit. I''m currently in 10th grade and love exploring AI, building projects, and finding creative ways to use technology. Outside of STEM, I enjoy creating digital art. A fun fact about me is that I speak four languages!', array['ai-playground']::text[]),
  ('shivani-venkata-subramanian', 'Shivani Venkata Subramanian', 'Computer Science Lead; AI Playground Track Lead', 'ambassadors', false, '/team/shivani-venkata-subramanian.jpg', 'Shivani is a junior at EHS who leads the Computer Science section of the Summit''s TechVerse discipline. She is also a track lead for the AI Playground Workshop. Shivani loves dancing and has been doing Indian classical dance since she was 7. A fun fact about Shivani is that she enjoys playing tennis in her free time.', array['ai-playground']::text[]),
  ('markus-leung', 'Markus Leung', 'Engineering Presentations Track Lead', 'ambassadors', false, null, 'I''m leading the Engineering Presentations track for the Summit. In my free time, I enjoy gaming on the second floor of the library and playing soccer, though I''m not very good at it. I''m in 9th grade, and a fun fact about me is that, unlike most people, I have a passion for mathematics.', array['techverse-engineering']::text[]),
  ('jahnavi-nimmakayala', 'Jahnavi Nimmakayala', 'BioSphere Presentations Track Lead', 'ambassadors', false, null, 'I''m leading the BioSphere Presentations track for Emerald Summit ''27. Currently, I''m in 11th grade. In my free time, I love to draw, read, hang out with my friends, and travel.', array['biosphere']::text[]),
  ('karthik-singamsetty', 'Karthik Singamsetty', 'ImagineX Co-Discipline Lead; Music Performance Track Lead', 'ambassadors', false, '/team/karthik-singamsetty.jpg', 'I''m leading the Music Performance track and co-leading ImagineX as a whole. I play in the school Jazz Band and Marching Band, and I''ve been playing music for almost a decade. I am in 11th grade, and I also enjoy writing and playing video games.', array['imaginex']::text[]),
  ('riddhi-krishnan', 'Riddhi Krishnan', 'Event Organization Lead', 'organizers', true, '/team/riddhi-krishnan.jpg', 'My name is Riddhi, and I''m in 11th grade. I''m one of the event organization leads for Emerald Summit ''27! When I''m not studying or planning the Summit, I love to read, sing, play the piano, and listen to music. One fun fact about me is that my favorite movie is Tangled!', array[]::text[]),
  ('guhan-bala', 'Guhan Bala', 'Ambassador Lead; TechVerse Engineering Lead; Product Design Track Lead', 'ambassadors', true, null, 'Hi, I''m in 11th grade, and this is my third year being part of the Summit and my second year helping lead it, specifically the Product Design track. One of my hobbies is tinkering with electronics, and a fun fact is that I once fixed an iPhone 5s that way.', array['techverse-engineering', 'product-design']::text[]),
  ('anushka', 'Anushka Pethe', 'Event Organization Lead', 'organizers', false, '/team/anushka.jpg', 'I am part of the Event Organization Team for the Emerald Summit. One of my hobbies is palm reading, so if you want your future read, come find me! I''m a junior, and a fun fact about me is that I''ve been to over 15 countries!', array[]::text[]),
  ('nihtahli-anand', 'Nihtahli Anand', 'Event Organization Lead', 'organizers', false, '/team/nihtahli-anand.jpg', 'Hi! My name is Nihtahli, and I''m a junior at Emerald High School. I''m one of the Event Organization Leads for the Emerald Summit ''27 and the Overall Discipline Lead for TechVerse. I also help develop the Summit''s registration website! Outside of school, I enjoy reading and archery. A fun fact about me is that I''m left-handed!', array[]::text[]),
  ('arjun-mahajan', 'Arjun Mahajan', 'Lead Developer', 'developers', false, null, 'Co-leads development of the Emerald Summit website and app.', array[]::text[]),
  ('akhil-muthyala', 'Akhil Muthyala', 'Lead Developer', 'developers', false, '/team/akhil-muthyala.jpg', 'Hi, my name is Akhil and I''m a junior at Emerald High School. I''m one of the lead developers of the Emerald Summit website and app. A fun fact about me is that volleyball is my favorite sport, and I play for both our school and a club team.', array[]::text[]),
  ('arush-singh', 'Arush Singh', 'Developer', 'developers', false, null, 'Builds and tests the Emerald Summit website and app.', array[]::text[]),
  ('mr-paliwal', 'Mr. Paliwal', 'President, EHS Academic Foundation', 'eaf', false, null, 'President of the EHS Academic Foundation. He oversees all of its initiatives and likes to play cricket in his free time.', array[]::text[]),
  ('ms-deepa', 'Ms. Deepa', 'EAF Board Member', 'eaf', false, null, 'Serves on the EHS Academic Foundation board.', array[]::text[]),
  ('veena', 'Veena', 'EAF Board Member', 'eaf', false, null, 'Serves on the EHS Academic Foundation board.', array[]::text[]),
  ('mr-anand', 'Mr. Anand', 'EAF Board Member', 'eaf', false, null, 'Serves on the EHS Academic Foundation board.', array[]::text[])
on conflict (id) do nothing;

-- 3. Checks shared by the save functions --------------------------------------
-- A photo is the website's own /team/ file or one in the team_photos bucket.
create or replace function private.team_photo_ok(p_url text, p_folder text)
returns boolean language sql immutable as $$
  select p_url is null
      or p_url ~ '^/team/[A-Za-z0-9._-]+$'
      or (p_folder is null and starts_with(p_url, 'https://dgrskmykbkvphnaasfzl.supabase.co/storage/v1/object/public/team_photos/'))
      or (p_folder is not null and starts_with(p_url, 'https://dgrskmykbkvphnaasfzl.supabase.co/storage/v1/object/public/team_photos/' || p_folder || '/'));
$$;

-- 4. The public list (Team page, discipline Team tabs) ----------------------------
create or replace function public.public_team_members()
returns table (id text, name text, role text, section text, leads_section boolean,
               photo_url text, bio text, affiliations text[])
language sql stable security definer set search_path = public as $$
  select t.id, t.name, t.role, t.section, t.leads_section, t.photo_url, t.bio, t.affiliations
    from public.team_members t
   order by t.name;
$$;
revoke all on function public.public_team_members() from public;
grant execute on function public.public_team_members() to anon, authenticated;

-- 5. A member's own profile ---------------------------------------------------------
-- The signed-in person's Team profile, if an admin linked one (none: no rows).
create or replace function public.my_team_member()
returns table (id text, name text, role text, section text, leads_section boolean,
               photo_url text, bio text, affiliations text[])
language sql stable security definer set search_path = public as $$
  select t.id, t.name, t.role, t.section, t.leads_section, t.photo_url, t.bio, t.affiliations
    from public.team_members t
   where auth.uid() is not null and t.user_id = auth.uid();
$$;
revoke all on function public.my_team_member() from public, anon;
grant execute on function public.my_team_member() to authenticated;

-- Bio and photo only. The photo must be in their own team_photos folder, or
-- the one they already have (so a seeded /team/ photo can stay).
create or replace function public.edit_my_team_profile(p_bio text, p_photo_url text)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_row   public.team_members%rowtype;
  v_bio   text := btrim(coalesce(p_bio, ''));
  v_photo text := nullif(btrim(coalesce(p_photo_url, '')), '');
begin
  if auth.uid() is null then
    raise exception 'not_signed_in';
  end if;
  select * into v_row from public.team_members where user_id = auth.uid() for update;
  if not found then
    return 'not_linked';
  end if;
  if length(v_bio) > 2000 then
    raise exception 'bio_too_long';
  end if;
  if v_photo is distinct from v_row.photo_url
     and not private.team_photo_ok(v_photo, auth.uid()::text) then
    raise exception 'photo_not_in_own_folder';
  end if;
  update public.team_members
     set bio = v_bio, photo_url = v_photo, updated_at = now()
   where id = v_row.id;
  return 'ok';
end;
$$;
revoke all on function public.edit_my_team_profile(text, text) from public, anon;
grant execute on function public.edit_my_team_profile(text, text) to authenticated;

-- 6. Admins -----------------------------------------------------------------------
-- Every profile with its linked account, and, when it has none, the one
-- account whose name matches exactly and is not linked elsewhere.
create or replace function public.admin_team_members()
returns table (id text, name text, role text, section text, leads_section boolean,
               photo_url text, bio text, affiliations text[],
               user_id uuid, account_name text, account_email text, account_role text,
               suggested_user_id uuid, suggested_name text, suggested_email text)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can see this';
  end if;
  return query
  select t.id, t.name, t.role, t.section, t.leads_section, t.photo_url, t.bio, t.affiliations,
         t.user_id, p.full_name, p.email, p.role,
         s.id, s.full_name, s.email
    from public.team_members t
    left join public.profiles p on p.id = t.user_id
    left join lateral (
      select c.id, c.full_name, c.email
        from public.profiles c
       where t.user_id is null
         and lower(btrim(c.full_name)) = lower(btrim(t.name))
         and not exists (select 1 from public.team_members o where o.user_id = c.id)
         and (select count(*) from public.profiles d
               where lower(btrim(d.full_name)) = lower(btrim(t.name))) = 1
       limit 1
    ) s on true
   order by t.name;
end;
$$;
revoke all on function public.admin_team_members() from public, anon;
grant execute on function public.admin_team_members() to authenticated;

-- Accounts to link, by name or email (at most 20).
create or replace function public.admin_find_accounts(p_query text)
returns table (id uuid, full_name text, email text, role text, team_id text)
language plpgsql stable security definer set search_path = public as $$
declare
  v_q text := btrim(coalesce(p_query, ''));
begin
  if not public.is_admin() then
    raise exception 'Only admins can search accounts';
  end if;
  if length(v_q) < 2 then
    return;
  end if;
  return query
  select p.id, p.full_name, p.email, p.role, t.id
    from public.profiles p
    left join public.team_members t on t.user_id = p.id
   where p.full_name ilike '%' || v_q || '%' or p.email ilike '%' || v_q || '%'
   order by p.full_name nulls last
   limit 20;
end;
$$;
revoke all on function public.admin_find_accounts(text) from public, anon;
grant execute on function public.admin_find_accounts(text) to authenticated;

-- Create (p_id null: the id is made from the name) or update a Team profile.
-- p_member may hold name, role, section, leads_section, photo_url, bio and
-- affiliations; keys left out keep their value. Returns the id.
create or replace function public.admin_save_team_member(p_id text, p_member jsonb)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_in    jsonb := coalesce(p_member, '{}'::jsonb);
  v_row   public.team_members%rowtype;
  v_key   text;
  v_base  text;
  v_id    text;
  v_n     int := 1;
  v_aff   text[];
begin
  if not public.is_admin() then
    raise exception 'Only admins can edit the Team';
  end if;
  if jsonb_typeof(v_in) <> 'object' then
    raise exception 'member_not_an_object';
  end if;
  for v_key in select jsonb_object_keys(v_in) loop
    if not (v_key = any (array['name', 'role', 'section', 'leads_section', 'photo_url', 'bio', 'affiliations'])) then
      raise exception 'field_not_editable: %', v_key;
    end if;
  end loop;

  if p_id is null then
    v_base := trim(both '-' from regexp_replace(lower(coalesce(v_in->>'name', '')), '[^a-z0-9]+', '-', 'g'));
    v_base := left(coalesce(nullif(v_base, ''), 'member'), 70);
    v_id := v_base;
    while exists (select 1 from public.team_members where team_members.id = v_id) loop
      v_n := v_n + 1;
      v_id := v_base || '-' || v_n;
    end loop;
    v_row.id := v_id;
    v_row.role := '';
    v_row.bio := '';
    v_row.leads_section := false;
    v_row.affiliations := '{}';
  else
    select * into v_row from public.team_members where team_members.id = p_id for update;
    if not found then
      return 'not_found';
    end if;
  end if;

  if v_in ? 'name' then v_row.name := btrim(coalesce(v_in->>'name', '')); end if;
  if v_in ? 'role' then v_row.role := btrim(coalesce(v_in->>'role', '')); end if;
  if v_in ? 'section' then v_row.section := v_in->>'section'; end if;
  if v_in ? 'leads_section' then v_row.leads_section := coalesce((v_in->>'leads_section')::boolean, false); end if;
  if v_in ? 'photo_url' then v_row.photo_url := nullif(btrim(coalesce(v_in->>'photo_url', '')), ''); end if;
  if v_in ? 'bio' then v_row.bio := btrim(coalesce(v_in->>'bio', '')); end if;
  if v_in ? 'affiliations' then
    if jsonb_typeof(v_in->'affiliations') <> 'array' then
      raise exception 'affiliations_not_a_list';
    end if;
    select coalesce(array_agg(distinct a), '{}') into v_aff
      from jsonb_array_elements_text(v_in->'affiliations') a;
    if exists (select 1 from unnest(v_aff) a where a !~ '^[a-z0-9-]{1,60}$') then
      raise exception 'affiliation_not_a_key';
    end if;
    v_row.affiliations := v_aff;
  end if;

  if coalesce(v_row.name, '') = '' then
    raise exception 'name_required';
  end if;
  if v_row.section is null then
    raise exception 'section_required';
  end if;
  if not private.team_photo_ok(v_row.photo_url, null) then
    raise exception 'photo_not_allowed';
  end if;

  insert into public.team_members (id, name, role, section, leads_section, photo_url, bio, affiliations)
  values (v_row.id, v_row.name, v_row.role, v_row.section, v_row.leads_section, v_row.photo_url, v_row.bio, v_row.affiliations)
  on conflict (id) do update
    set name = excluded.name, role = excluded.role, section = excluded.section,
        leads_section = excluded.leads_section, photo_url = excluded.photo_url,
        bio = excluded.bio, affiliations = excluded.affiliations, updated_at = now();
  return v_row.id;
end;
$$;
revoke all on function public.admin_save_team_member(text, jsonb) from public, anon;
grant execute on function public.admin_save_team_member(text, jsonb) to authenticated;

create or replace function public.admin_delete_team_member(p_id text)
returns text language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can edit the Team';
  end if;
  delete from public.team_members where id = p_id;
  return case when found then 'ok' else 'not_found' end;
end;
$$;
revoke all on function public.admin_delete_team_member(text) from public, anon;
grant execute on function public.admin_delete_team_member(text) to authenticated;

-- Link a Team profile to an account (p_user_id null unlinks). An account can
-- be linked to one Team profile only.
create or replace function public.admin_link_team_member(p_id text, p_user_id uuid)
returns text language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can edit the Team';
  end if;
  if not exists (select 1 from public.team_members where id = p_id) then
    return 'not_found';
  end if;
  if p_user_id is not null then
    if not exists (select 1 from public.profiles where id = p_user_id) then
      return 'no_account';
    end if;
    if exists (select 1 from public.team_members where user_id = p_user_id and id <> p_id) then
      return 'account_already_linked';
    end if;
  end if;
  update public.team_members set user_id = p_user_id, updated_at = now() where id = p_id;
  return 'ok';
end;
$$;
revoke all on function public.admin_link_team_member(text, uuid) from public, anon;
grant execute on function public.admin_link_team_member(text, uuid) to authenticated;

-- 7. Team photos ------------------------------------------------------------------
-- Public read. Each person writes only their own folder
-- (team_photos/<user id>/); admins write any folder.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('team_photos', 'team_photos', true, 5242880,
        array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public = true,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Own folder write team_photos" on storage.objects;
create policy "Own folder write team_photos"
  on storage.objects for insert to authenticated
  with check (bucket_id = 'team_photos'
              and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "Own folder update team_photos" on storage.objects;
create policy "Own folder update team_photos"
  on storage.objects for update to authenticated
  using (bucket_id = 'team_photos'
         and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "Own folder delete team_photos" on storage.objects;
create policy "Own folder delete team_photos"
  on storage.objects for delete to authenticated
  using (bucket_id = 'team_photos'
         and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "Own folder read team_photos" on storage.objects;
create policy "Own folder read team_photos"
  on storage.objects for select to authenticated
  using (bucket_id = 'team_photos'
         and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "Admin write team_photos" on storage.objects;
create policy "Admin write team_photos"
  on storage.objects for insert to authenticated
  with check (bucket_id = 'team_photos' and (select public.is_admin()));

drop policy if exists "Admin update team_photos" on storage.objects;
create policy "Admin update team_photos"
  on storage.objects for update to authenticated
  using (bucket_id = 'team_photos' and (select public.is_admin()));

drop policy if exists "Admin delete team_photos" on storage.objects;
create policy "Admin delete team_photos"
  on storage.objects for delete to authenticated
  using (bucket_id = 'team_photos' and (select public.is_admin()));

drop policy if exists "Admin read team_photos" on storage.objects;
create policy "Admin read team_photos"
  on storage.objects for select to authenticated
  using (bucket_id = 'team_photos' and (select public.is_admin()));
