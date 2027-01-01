-- =========================================================
-- CARBON — PART 1 SQL (Non-destructive)
-- Safe to run in Supabase Dashboard → SQL Editor → Run
-- Never deletes messages, profiles, posts, or follows.
-- =========================================================

-- 1. Ensure expected optional columns exist on profiles
alter table public.profiles add column if not exists display_name text default '';
alter table public.profiles add column if not exists bio text default '';
alter table public.profiles add column if not exists avatar_url text default '';
alter table public.profiles add column if not exists banner_url text default '';
alter table public.profiles add column if not exists website text default '';
alter table public.profiles add column if not exists location text default '';
alter table public.profiles add column if not exists status_note text default '';
alter table public.profiles add column if not exists is_verified boolean default false;
alter table public.profiles add column if not exists is_online boolean default false;
alter table public.profiles add column if not exists updated_at timestamptz not null default now();

-- 2. Re-point messages from any duplicate DM conversations to one canonical conversation ID
--    (keeps the conversation with the most messages, or latest updated_at) without deleting messages.
with ranked_dms as (
  select
    c.id,
    (select array_agg(x order by x) from unnest(c.member_ids) x) as pair_key,
    row_number() over (
      partition by (select array_agg(x order by x) from unnest(c.member_ids) x)
      order by
        (select count(*) from public.messages m where m.conversation_id = c.id) desc,
        c.updated_at desc,
        c.id asc
    ) as rn
  from public.conversations c
  where array_length(c.member_ids, 1) = 2
),
winners as (
  select pair_key, id as winner_id from ranked_dms where rn = 1
),
losers as (
  select r.id as loser_id, w.winner_id
  from ranked_dms r
  join winners w on w.pair_key = r.pair_key
  where r.rn > 1
)
update public.messages m
set conversation_id = l.winner_id
from losers l
where m.conversation_id = l.loser_id;

-- 3. Optional read-only check: list any remaining duplicate DM pairs in your DB (does NOT delete anything)
select
  (select array_agg(x order by x) from unnest(member_ids) x) as pair_users,
  count(*) as conversation_rows,
  array_agg(id order by updated_at desc) as conversation_ids
from public.conversations
where array_length(member_ids, 1) = 2
group by 1
having count(*) > 1;
