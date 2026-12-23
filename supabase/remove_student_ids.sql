-- Student IDs are no longer collected (Dec 22, 2026).
-- 1. Drops the answer from anything saved to a profile, so app versions that
--    still ask for it can't store one.
-- 2. Deletes every student ID already saved. This cannot be undone.
-- The hours sheet's Student ID column goes blank on its next rewrite.
-- Safe to re-run.

begin;

create or replace function public.profiles_drop_student_id()
returns trigger
language plpgsql set search_path = public as $$
begin
  new.details := new.details - 'student_id';
  return new;
end;
$$;

drop trigger if exists profiles_drop_student_id on public.profiles;
create trigger profiles_drop_student_id
  before insert or update on public.profiles
  for each row when (new.details ? 'student_id')
  execute function public.profiles_drop_student_id();

update public.profiles
   set details = details - 'student_id'
 where details ? 'student_id';

commit;
