-- Emerald Summit: announcement files must be the poster's own uploads
-- Run AFTER announcement_edits.sql. Safe to re-run. Adds a check only; no
-- columns change and no existing row is touched.
--
-- Why: the attachments column is JSON the client writes. Without a check, a
-- track organizer could save a post whose "file" points at another site (a
-- phishing page, or any link the phone will open), or whose path names
-- someone else's upload, so that an organizer deleting the post also deletes
-- that other person's file. The app already ignores such files when it reads
-- them; this stops them being saved at all, from the app, the website or the
-- API.
--
-- Rule, for every element of attachments on INSERT, and on UPDATE when the
-- attachments change:
--   * path sits in the poster's folder: '<created_by>/...' (admins may also
--     use their own folder), with no '..';
--   * url is exactly this project's public URL for that path.
-- Writes by SECURITY DEFINER functions (the system's own notices) are not
-- checked, same as announcement_edit_guard.
--
-- If the project ever moves to a custom domain, change base below, and the
-- app's Announcement.storageRoot check (lib/models/models.dart) with it.
--
-- Account deletion and photos: delete_my_account.sql is unchanged. Supabase
-- blocks deleting files by removing storage.objects rows in SQL, so the app
-- removes the person's headshot through the Storage API right after the
-- account is deleted (lib/widgets/delete_account_dialog.dart). The website's
-- Delete account should do the same.

create or replace function public.announcement_attachments_ok(
  poster uuid,
  attachments jsonb
)
returns boolean
language plpgsql
stable
set search_path = public
as $$
declare
  base constant text :=
    'https://dgrskmykbkvphnaasfzl.supabase.co/storage/v1/object/public/announcement_attachments/';
  item jsonb;
  p text;
begin
  if attachments is null or jsonb_typeof(attachments) <> 'array' then
    return attachments is null;
  end if;
  for item in select * from jsonb_array_elements(attachments) loop
    if jsonb_typeof(item) <> 'object' then
      return false;
    end if;
    p := coalesce(item->>'path', '');
    if p = '' or p like '%..%' then
      return false;
    end if;
    if not (
      (poster is not null and p like poster::text || '/%')
      or (public.is_admin() and p like auth.uid()::text || '/%')
    ) then
      return false;
    end if;
    if coalesce(item->>'url', '') <> base || p then
      return false;
    end if;
  end loop;
  return true;
end;
$$;

create or replace function public.announcement_attachment_check()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user <> 'authenticated' then
    return new;
  end if;
  if tg_op = 'UPDATE' and new.attachments is not distinct from old.attachments then
    return new;
  end if;
  if not public.announcement_attachments_ok(new.created_by, new.attachments) then
    raise exception 'bad_attachment'
      using hint = 'Attachments must be files uploaded to your own folder.';
  end if;
  return new;
end;
$$;

-- Named to sort after announcement_edit_guard, so created_by is already the
-- row's real poster when this runs on an update.
drop trigger if exists announcement_z_attachment_check on public.announcements;
create trigger announcement_z_attachment_check
  before insert or update on public.announcements
  for each row execute function public.announcement_attachment_check();
