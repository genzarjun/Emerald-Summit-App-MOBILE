-- remove_push_sheet.sql: takes out pushes written in a Google Sheet (Dec 2026).
-- Admins use Profile -> Send a notification instead. Run once on a database
-- that had the old push_switch_and_sheet.sql, together with push_switch.sql.
-- A fresh project doesn't need it. Safe to re-run.
--
-- Doesn't touch the volunteer / organizer lists or the hours sheet.
-- Afterwards:
--   supabase functions delete push-sheet
--   supabase secrets unset PUSH_SHEET_ID

select cron.unschedule('push-sheet')
 where exists (select 1 from cron.job where jobname = 'push-sheet');

drop function if exists private.flush_push_sheet();
drop function if exists public.send_sheet_push(text, timestamptz, text, boolean, text[], text[], text, text);
drop table if exists public.sheet_pushes;

delete from public.announcements
 where title = 'Problem with the push sheet' and audience = 'Personal';
delete from private.push_cooldowns where key = 'Problem with the push sheet';
