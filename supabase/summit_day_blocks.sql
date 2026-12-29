-- Emerald Summit: the parts of the Summit day everyone shares (check-in, the
-- keynote, lunch, closing). Additive only; safe to re-run.
--
-- The website and the app both read these rows, so a change here reaches
-- both without a deploy or an App Store build. Before Dec 28, 2026 each had its
-- own copy of the times in its code, and moving the day left the app wrong.
--
-- To change a time, a name or the keynote speaker: Table Editor →
-- summit_day_blocks, or
--   update public.summit_day_blocks
--      set start_time = '09:30', end_time = '10:15' where id = 'keynote';
--   update public.summit_day_blocks set speaker = '<name>' where id = 'keynote';
-- People see it the next time they open the site or the app. Track times are
-- in public.sessions; to move the whole day, change both tables.
--
--   is_break   not an event (check-in, lunch): a quieter band in the calendar.
--   required   on everyone's day (My Schedule / My Day and Home), with no way
--              to take it off. Not a track: no seat, and it never counts toward
--              max_participating.
--   speaker    the line under the title; blank shows nothing.
--
-- Nobody can write these through the API: only the dashboard and SQL editor.

create table if not exists public.summit_day_blocks (
  id         text primary key,
  title      text not null check (btrim(title) <> ''),
  -- Two-digit 24-hour text, like public.sessions.
  start_time text not null check (start_time ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
  end_time   text not null check (end_time ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
  is_break   boolean not null default false,
  required   boolean not null default false,
  speaker    text not null default '',
  about      text not null default '',
  check (start_time < end_time)
);

-- Re-running never puts an edited row back.
insert into public.summit_day_blocks
  (id, title, start_time, end_time, is_break, required, speaker, about)
values
  ('check-in', 'Check-in and Setup',  '08:30', '09:30', true,  false, '', ''),
  ('keynote',  'Welcome and keynote', '09:30', '10:15', false, true,
   'Speaker to be announced',
   'The whole Summit together before the tracks begin. Everyone attends.'),
  ('lunch',    'Lunch',               '13:00', '13:45', true,  false, '', ''),
  ('closing',  'Closing',             '16:00', '16:30', false, false, '', '')
on conflict (id) do nothing;

alter table public.summit_day_blocks enable row level security;

drop policy if exists "Anyone reads the Summit day" on public.summit_day_blocks;
create policy "Anyone reads the Summit day"
  on public.summit_day_blocks for select
  to anon, authenticated
  using (true);

revoke all on public.summit_day_blocks from anon, authenticated;
grant select on public.summit_day_blocks to anon, authenticated;
