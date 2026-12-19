-- Experts cannot change their own name (website, Dec 19, 2026).
--
-- An expert's name is what the Experts page, their track pages and discipline
-- pages show once they are verified, so only an admin changes it
-- (admin_edit_expert, step 80). Any other write to an expert's profile keeps
-- the old name, the same way profiles_guard_beamentor keeps its columns.
--
-- Allowed: an admin's write (is_admin(), which also covers admin_edit_expert,
-- since auth.uid() is still the admin inside it), a write with no signed-in
-- user (the SQL editor, the service role), and an expert adding a name when
-- they have none yet. Everything else about the profile saves as before.
--
-- Safe to re-run.

create or replace function public.profiles_guard_expert_name()
returns trigger language plpgsql as $$
begin
  if old.role = 'expert'
     and new.role = 'expert'
     and new.full_name is distinct from old.full_name
     and btrim(coalesce(old.full_name, '')) <> ''
     and auth.uid() is not null
     and not public.is_admin() then
    new.full_name := old.full_name;
  end if;
  return new;
end;
$$;

drop trigger if exists profiles_guard_expert_name on public.profiles;
create trigger profiles_guard_expert_name
  before update on public.profiles
  for each row execute function public.profiles_guard_expert_name();
