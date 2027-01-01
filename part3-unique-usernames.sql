-- =========================================================
-- CARBON — PART 3 SQL: UNIQUE USERNAMES (Non-destructive)
-- Paste into Supabase Dashboard → SQL Editor → Run
-- Does NOT rename or delete any existing accounts.
-- =========================================================

-- 1. Check for existing case-insensitive duplicate usernames (read-only)
select
  lower(username) as normalized_username,
  count(*) as duplicate_count,
  array_agg(id) as user_ids,
  array_agg(username) as raw_usernames
from public.profiles
group by lower(username)
having count(*) > 1;

-- 2. Enforce case-insensitive uniqueness in the database (only if no duplicates exist)
do $$
begin
  if exists (
    select 1
    from public.profiles
    group by lower(username)
    having count(*) > 1
  ) then
    raise notice 'Duplicate usernames found above. Resolve them manually first, then re-run this SQL to add the unique index.';
  else
    create unique index if not exists profiles_username_lower_uidx
      on public.profiles (lower(username));
    raise notice 'Unique index profiles_username_lower_uidx is active.';
  end if;
end $$;

-- 3. Enforce 3-20 chars (letters, numbers, dot, underscore) and reserved names for NEW/UPDATED rows (NOT VALID keeps legacy rows untouched)
do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'profiles_username_format_chk'
  ) then
    alter table public.profiles
      add constraint profiles_username_format_chk
      check (lower(username) ~ '^[a-z0-9._]{3,20}$') not valid;
  end if;
  if not exists (
    select 1 from pg_constraint where conname = 'profiles_username_reserved_chk'
  ) then
    alter table public.profiles
      add constraint profiles_username_reserved_chk
      check (lower(username) not in ('admin', 'carbon', 'support')) not valid;
  end if;
end $$;

-- 4. Public RPC to check username availability + return 3 available suggestions (works BEFORE login!)
create or replace function public.check_username_availability(
  p_username text,
  p_exclude_user_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_clean text := lower(regexp_replace(trim(coalesce(p_username, '')), '^@+', ''));
  v_taken boolean := false;
  v_base text;
  v_cand text;
  v_sugs text[] := array[]::text[];
  v_candidates text[];
begin
  if v_clean !~ '^[a-z0-9._]{3,20}$' then
    return jsonb_build_object(
      'available', false,
      'reason', 'format',
      'suggestions', '[]'::jsonb
    );
  end if;

  if v_clean in ('admin', 'carbon', 'support') then
    v_base := left(regexp_replace(v_clean, '[^a-z0-9._]', '', 'g'), 14);
    v_candidates := array[v_base || '_1', v_base || '.hq', v_base || '_app', v_base || '2', v_base || '.me', v_base || '_01'];
    foreach v_cand in array v_candidates loop
      exit when coalesce(array_length(v_sugs, 1), 0) >= 3;
      if v_cand ~ '^[a-z0-9._]{3,20}$'
         and v_cand not in ('admin', 'carbon', 'support')
         and not exists (select 1 from public.profiles p where lower(p.username) = v_cand) then
        v_sugs := array_append(v_sugs, v_cand);
      end if;
    end loop;
    return jsonb_build_object(
      'available', false,
      'reason', 'reserved',
      'suggestions', to_jsonb(v_sugs)
    );
  end if;

  select exists (
    select 1
    from public.profiles p
    where lower(p.username) = v_clean
      and (p_exclude_user_id is null or p.id <> p_exclude_user_id)
  ) into v_taken;

  if not v_taken then
    return jsonb_build_object(
      'available', true,
      'reason', 'ok',
      'suggestions', '[]'::jsonb
    );
  end if;

  v_base := left(regexp_replace(v_clean, '[^a-z0-9._]', '', 'g'), 14);
  v_candidates := array[
    v_base || '_1',
    v_base || '.' || to_char(now(), 'YY'),
    v_base || '.hq',
    v_base || '_01',
    v_base || '_app',
    v_base || '.me',
    v_base || '2',
    v_base || '3'
  ];
  foreach v_cand in array v_candidates loop
    exit when coalesce(array_length(v_sugs, 1), 0) >= 3;
    if v_cand ~ '^[a-z0-9._]{3,20}$'
       and v_cand not in ('admin', 'carbon', 'support')
       and not exists (select 1 from public.profiles p where lower(p.username) = v_cand) then
      v_sugs := array_append(v_sugs, v_cand);
    end if;
  end loop;

  return jsonb_build_object(
    'available', false,
    'reason', 'taken',
    'suggestions', to_jsonb(v_sugs)
  );
end;
$$;

grant execute on function public.check_username_availability(text, uuid) to anon, authenticated;
