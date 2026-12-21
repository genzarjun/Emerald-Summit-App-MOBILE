-- The Team link search matches any word of the name (website, Dec 20, 2026).
--
-- Replaces step 82's admin_find_accounts. The Link dialog fills in the Team
-- profile's full name, and the old search needed that whole phrase in the
-- account's name or email, so "Sanika Kris" never found the account named
-- "Sanika K". Now each word of 2 or more letters is searched on its own in
-- the name and email. The whole phrase comes first, then accounts whose name
-- words match more of the searched words (an initial counts: "Sanika K" for
-- "Sanika Kris"), then more words anywhere, then by name. Still at most 20,
-- admins only.
--
-- Run after step 82. Safe to re-run.

create or replace function public.admin_find_accounts(p_query text)
returns table (id uuid, full_name text, email text, role text, team_id text)
language plpgsql stable security definer set search_path = public as $$
declare
  v_q text := btrim(coalesce(p_query, ''));
  v_words text[];
begin
  if not public.is_admin() then
    raise exception 'Only admins can search accounts';
  end if;
  if length(v_q) < 2 then
    return;
  end if;
  select coalesce(array_agg(distinct w), '{}') into v_words
    from regexp_split_to_table(lower(v_q), '\s+') w
   where length(w) >= 2;
  if cardinality(v_words) = 0 then
    v_words := array[lower(v_q)];
  end if;
  return query
  select p.id, p.full_name, p.email, p.role, t.id
    from public.profiles p
    left join public.team_members t on t.user_id = p.id
    cross join lateral (
      select count(*) as hits
        from unnest(v_words) w
       where p.full_name ilike '%' || w || '%' or p.email ilike '%' || w || '%'
    ) m
    -- Searched words that match a word of the account's name from its start,
    -- either way round, so the initial "K" counts for "Kris" while
    -- "Krishnan" counts for "Kris" too.
    cross join lateral (
      select count(*) as hits
        from unnest(v_words) w
       where exists (
         select 1 from regexp_split_to_table(lower(coalesce(p.full_name, '')), '[^[:alnum:]]+') nw
          where nw <> '' and (starts_with(nw, w) or starts_with(w, nw))
       )
    ) n
   where m.hits > 0
   order by (p.full_name ilike '%' || v_q || '%' or p.email ilike '%' || v_q || '%') desc,
            n.hits desc,
            m.hits desc,
            lower(p.full_name) nulls last
   limit 20;
end;
$$;
revoke all on function public.admin_find_accounts(text) from public, anon;
grant execute on function public.admin_find_accounts(text) to authenticated;
