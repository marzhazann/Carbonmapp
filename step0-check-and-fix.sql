-- =====================================================================
-- CARBON — STEP 0: CHECK & FIX (Idempotent, Non-destructive, RLS)
-- Safe to run in Supabase Dashboard → SQL Editor → Run
-- Never deletes profiles, posts, follows, comments, or messages.
-- Uses ZERO Supabase Storage buckets (media lives exclusively in Cloudinary).
-- =====================================================================

-- 1. Profiles columns for presence, email, timestamps & clean names
alter table public.profiles add column if not exists email text;
alter table public.profiles add column if not exists display_name text default '';
alter table public.profiles add column if not exists full_name text default '';
alter table public.profiles add column if not exists bio text default '';
alter table public.profiles add column if not exists avatar_url text default '';
alter table public.profiles add column if not exists banner_url text default '';
alter table public.profiles add column if not exists website text default '';
alter table public.profiles add column if not exists location text default '';
alter table public.profiles add column if not exists gender text;
alter table public.profiles add column if not exists allow_messages_from text default 'followers';
alter table public.profiles add column if not exists is_private boolean not null default false;
alter table public.profiles add column if not exists comments_enabled boolean not null default false;
alter table public.profiles add column if not exists is_online boolean default false;
alter table public.profiles add column if not exists last_seen_at timestamptz default now();
alter table public.profiles add column if not exists created_at timestamptz not null default now();
alter table public.profiles add column if not exists updated_at timestamptz not null default now();

-- Unify allow_messages_from CHECK constraint (prevents error 23514 on signup)
do $$
declare
  r record;
begin
  for r in
    select c.conname
    from pg_constraint c
    join pg_class t on t.oid = c.conrelid
    join pg_namespace n on n.oid = t.relnamespace
    where n.nspname = 'public'
      and t.relname = 'profiles'
      and c.contype = 'c'
      and pg_get_constraintdef(c.oid) ilike '%allow_messages_from%'
  loop
    execute format('alter table public.profiles drop constraint if exists %I', r.conname);
  end loop;
end $$;

alter table public.profiles
  add constraint profiles_allow_messages_from_check
  check (
    allow_messages_from is null
    or allow_messages_from in ('everyone', 'following', 'followers', 'women_only', 'men_only', 'none')
  );

alter table public.profiles enable row level security;

drop policy if exists "Public profiles are viewable" on public.profiles;
create policy "Public profiles are viewable" on public.profiles
  for select using (true);

drop policy if exists "Users insert own profile" on public.profiles;
drop policy if exists "Users can insert their own profile" on public.profiles;
create policy "Users insert own profile" on public.profiles
  for insert to authenticated
  with check (auth.uid() = id);

drop policy if exists "Users update own profile" on public.profiles;
drop policy if exists "Users can update own profile" on public.profiles;
create policy "Users update own profile" on public.profiles
  for update to authenticated
  using (auth.uid() = id)
  with check (auth.uid() = id);

-- 2. Unique case-insensitive usernames (if no duplicates already exist)
do $$
begin
  if exists (
    select 1 from public.profiles
    where username is not null and trim(username) <> ''
    group by lower(username) having count(*) > 1
  ) then
    raise notice 'Duplicate usernames detected; resolve manually then re-run to enable unique index.';
  else
    create unique index if not exists profiles_username_lower_uidx
      on public.profiles (lower(username))
      where username is not null and trim(username) <> '';
  end if;
end $$;

-- 3. Posts columns for Cloudinary image/video reels
alter table public.posts add column if not exists media_type text default 'image';
alter table public.posts add column if not exists thumbnail_url text default '';

alter table public.posts enable row level security;

-- 4. Follows RLS (keeps follows saved across reloads)
alter table public.follows enable row level security;

drop policy if exists "Follows are viewable" on public.follows;
create policy "Follows are viewable" on public.follows
  for select using (true);

drop policy if exists "Users follow as themselves" on public.follows;
create policy "Users follow as themselves" on public.follows
  for insert to authenticated
  with check (auth.uid() = follower_id);

drop policy if exists "Users unfollow as themselves" on public.follows;
create policy "Users unfollow as themselves" on public.follows
  for delete to authenticated
  using (auth.uid() = follower_id);

-- 5. Comments RLS & author columns (keeps names visible)
alter table public.comments add column if not exists author_username text default '';
alter table public.comments add column if not exists author_name text default '';
alter table public.comments enable row level security;

drop policy if exists "Comments are viewable" on public.comments;
create policy "Comments are viewable" on public.comments
  for select using (true);

drop policy if exists "Users or post owners delete comments" on public.comments;
create policy "Users or post owners delete comments" on public.comments
  for delete to authenticated
  using (
    auth.uid() = user_id
    or exists (
      select 1 from public.posts p
      where p.id = comments.post_id and p.user_id = auth.uid()
    )
  );

-- 6. Messages columns for shared posts/reels, reactions, replies + strict block check
alter table public.messages add column if not exists shared_post_id uuid references public.posts(id) on delete set null;
alter table public.messages add column if not exists reactions jsonb default '{}'::jsonb;
alter table public.messages add column if not exists reply_to_id uuid references public.messages(id) on delete set null;
alter table public.messages enable row level security;

create or replace function public.is_blocked_between(p_a uuid, p_b uuid)
returns boolean
language sql
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.blocks b
    where (b.blocker_id = p_a and b.blocked_id = p_b)
       or (b.blocker_id = p_b and b.blocked_id = p_a)
  );
$$;
grant execute on function public.is_blocked_between(uuid, uuid) to authenticated;

drop policy if exists "Users view own messages" on public.messages;
create policy "Users view own messages" on public.messages
  for select to authenticated
  using (auth.uid() = sender_id or auth.uid() = recipient_id);

drop policy if exists "Users send own messages" on public.messages;
create policy "Users send own messages" on public.messages
  for insert to authenticated
  with check (
    auth.uid() = sender_id
    and (recipient_id is null or not public.is_blocked_between(auth.uid(), recipient_id))
  );

drop policy if exists "Recipients mark messages read" on public.messages;
create policy "Recipients mark messages read" on public.messages
  for update to authenticated
  using (auth.uid() = recipient_id or auth.uid() = sender_id);

-- 7. Realtime publication (safe if already added)
do $$ begin alter publication supabase_realtime add table public.follows; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.comments; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.messages; exception when duplicate_object then null; end $$;

-- 8. Read-only check: verify any duplicate usernames (should return 0 rows)
select lower(username) as normalized_username, count(*) as duplicate_count
from public.profiles
group by lower(username)
having count(*) > 1;
