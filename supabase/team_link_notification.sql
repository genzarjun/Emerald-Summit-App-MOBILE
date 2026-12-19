-- Linking a Team profile sends a notification (website, Dec 19, 2026).
--
-- Replaces step 82's admin_link_team_member. When an admin links someone's
-- account to their Team profile, that person gets a notice on the bell:
-- "You're on the Summit Team" / "Check your Team profile. You can change your
-- bio and photo in Edit profile." Tapping it opens Edit profile's "Your Team
-- profile" section. (The website first had a note on Home and Profile; a
-- notification replaced it the same day.) Relinking the same account or
-- unlinking sends nothing.
--
-- Run after step 82. Safe to re-run.

-- Link a Team profile to an account (p_user_id null unlinks). An account can
-- be linked to one Team profile only. Newly linking someone sends them a
-- notification; relinking the same account sends nothing.
create or replace function public.admin_link_team_member(p_id text, p_user_id uuid)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_before uuid;
begin
  if not public.is_admin() then
    raise exception 'Only admins can edit the Team';
  end if;
  select user_id into v_before from public.team_members where id = p_id for update;
  if not found then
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
  -- The website and app open Edit profile's "Your Team profile" for a notice
  -- with exactly this title (TEAM_NOTICE_TITLE in the website's
  -- src/models/notifications.ts).
  if p_user_id is not null and p_user_id is distinct from v_before then
    insert into public.notifications (user_id, kind, title, body)
    values (p_user_id, 'notice', 'You''re on the Summit Team',
            'Check your Team profile. You can change your bio and photo in Edit profile.');
  end if;
  return 'ok';
end;
$$;
revoke all on function public.admin_link_team_member(text, uuid) from public, anon;
grant execute on function public.admin_link_team_member(text, uuid) to authenticated;
