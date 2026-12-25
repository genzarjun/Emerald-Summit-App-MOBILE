-- What Archie asks at sign-up, in one place for the app and the website.
--
-- To change a question: Supabase → Table Editor → archie_questions, edit the
-- `question` cell and save. Both show the new words the next time someone
-- opens sign-up; no app build or website deploy is needed.
--
-- `id` is how the app and the website find a question: leave it alone. {name}
-- in "greeting" becomes the first name they just typed. If this table can't be
-- read, or a row is missing or blank, they use the copy built into each:
--   app       lib/models/archie_questions.dart
--   website   src/models/archieQuestions.ts
-- Which questions each role gets, their order, and whether they can be skipped
-- are still set in code (SummitRoleX.onboardingFields / onboardingFields).
--
-- Additive and safe to re-run: it never overwrites words changed later.
-- Run in the SQL editor or with `supabase db query --linked -f`.

create table if not exists public.archie_questions (
  id         text primary key,
  sort_order integer not null default 0,
  shown_to   text not null default '',
  question   text not null check (btrim(question) <> '')
);

comment on table public.archie_questions is
  'What Archie asks at sign-up, read by the app and the website. Edit the question column.';

alter table public.archie_questions enable row level security;

-- The words aren't private. Nobody can change them through the app or the
-- website: only from the Supabase dashboard.
revoke all on public.archie_questions from anon, authenticated;
grant select on public.archie_questions to anon, authenticated;

drop policy if exists "Anyone reads Archie's questions" on public.archie_questions;
create policy "Anyone reads Archie's questions"
  on public.archie_questions for select
  to anon, authenticated
  using (true);

insert into public.archie_questions (id, sort_order, shown_to, question) values
  ('name',             10, 'Everyone except experts, first',
   'Hi there! Let''s get your experience for the Emerald Summit ''27 started. What is your full name?'),
  ('name_expert',      20, 'Experts, first',
   'Hi there. Thank you for choosing to serve as an expert for the Emerald Summit ''27. Let''s get your experience started. What is your full name?'),
  ('greeting',         30, 'Everyone, in front of the second question. {name} is their first name',
   'Hi {name}!'),
  ('role',             40, 'Anyone who hasn''t picked a role yet (app only)',
   'How are you joining the Summit?'),
  ('school',           50, 'Participants',
   'Which school do you go to?'),
  ('school_spectator', 60, 'Parents and spectators',
   'Which school is your student at? If you''re a student, pick your own.'),
  ('grade',            70, 'Participants, organizers and student volunteers',
   'What grade are you in?'),
  ('parent_name',      72, '8th grade participants',
   'Since you''re in 8th grade, we need a parent or guardian''s details. What is their full name?'),
  ('parent_phone',     74, '8th grade participants',
   'What''s their mobile number? Organizers use it to reach them about you.'),
  ('parent_email',     76, '8th grade participants',
   'What''s their email address?'),
  ('phone_required',   80, 'Volunteers and organizers',
   'What''s your mobile number? Organizers use it on Summit day.'),
  ('phone_optional',   90, 'Participants and experts',
   'Want to add a mobile number? It is optional.'),
  ('title',           100, 'Experts',
   'What''s your job title?'),
  ('company',         110, 'Experts',
   'Where do you work?'),
  ('expertise',       120, 'Experts',
   'What''s your area of expertise?'),
  ('bio',             130, 'Experts',
   'Tell students about yourself. Please enter your bio.'),
  ('photo',           140, 'Experts, last',
   'Add a headshot so students can recognize you. You can skip this and add one later in the ''Edit profile'' section.')
on conflict (id) do nothing;
