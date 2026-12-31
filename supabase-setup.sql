-- =========================================================
-- CARBON — COMPLETE SUPABASE SETUP (v4.7.0)
-- Persistent Auth, Posts & Videos + Storage, Saved Posts,
-- Shared Likes & Comments, Persistent Follows (Followers/Following),
-- Real-Time Chat + Read Status, Notes, Notifications, Safety & Strict RLS
-- Paste into Supabase Dashboard → SQL Editor → Run
-- =========================================================

-- 1. PROFILES (public display info only; private emails stay in auth.users)
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text unique not null,
  display_name text default '',
  bio text default '',
  avatar_url text default '',
  banner_url text default '',
  website text default '',
  location text default '',
  status_note text default '',
  is_verified boolean default false,
  is_online boolean default false,
  updated_at timestamptz not null default now()
);
alter table public.profiles add column if not exists banner_url text default '';
alter table public.profiles add column if not exists bio text default '';
alter table public.profiles add column if not exists avatar_url text default '';
alter table public.profiles add column if not exists website text default '';
alter table public.profiles add column if not exists location text default '';
alter table public.profiles add column if not exists status_note text default '';
alter table public.profiles enable row level security;
drop policy if exists "Signed-in users view profiles" on public.profiles;
drop policy if exists "Users insert own profile" on public.profiles;
drop policy if exists "Users update own profile" on public.profiles;
create policy "Signed-in users view profiles" on public.profiles for select to authenticated using (true);
create policy "Users insert own profile" on public.profiles for insert to authenticated with check (auth.uid() = id);
create policy "Users update own profile" on public.profiles for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);

-- 2. POSTS & VIDEOS
create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  image_url text default '',
  storage_path text default '',
  media_type text default 'image',
  caption text default '',
  author_username text default '',
  author_name text default '',
  author_verified boolean default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.posts add column if not exists media_type text default 'image';
create index if not exists posts_created_at_idx on public.posts (created_at desc);
alter table public.posts enable row level security;
drop policy if exists "Signed-in users can view posts" on public.posts;
drop policy if exists "Users can insert own posts" on public.posts;
drop policy if exists "Users can update own posts" on public.posts;
drop policy if exists "Users can delete own posts" on public.posts;
create policy "Signed-in users can view posts" on public.posts for select to authenticated using (auth.role() = 'authenticated');
create policy "Users can insert own posts" on public.posts for insert to authenticated with check (auth.uid() = user_id);
create policy "Users can update own posts" on public.posts for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "Users can delete own posts" on public.posts for delete to authenticated using (auth.uid() = user_id);

-- 3. STORAGE BUCKET FOR POST IMAGES & VIDEOS
insert into storage.buckets (id, name, public)
values ('post-images', 'post-images', true)
on conflict (id) do nothing;
drop policy if exists "Signed-in users can view post images" on storage.objects;
drop policy if exists "Users can upload own post images" on storage.objects;
drop policy if exists "Users can update own post images" on storage.objects;
drop policy if exists "Users can delete own post images" on storage.objects;
create policy "Signed-in users can view post images" on storage.objects for select to public using (bucket_id = 'post-images');
create policy "Users can upload own post images" on storage.objects for insert to authenticated with check (bucket_id = 'post-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "Users can update own post images" on storage.objects for update to authenticated using (bucket_id = 'post-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "Users can delete own post images" on storage.objects for delete to authenticated using (bucket_id = 'post-images' and (storage.foldername(name))[1] = auth.uid()::text);

-- 4. CONVERSATIONS & REAL-TIME MESSAGES (with read receipts)
create table if not exists public.conversations (
  id text primary key,
  member_ids uuid[] not null,
  updated_at timestamptz not null default now()
);
alter table public.conversations enable row level security;
drop policy if exists "Members view own conversations" on public.conversations;
drop policy if exists "Members create conversations" on public.conversations;
drop policy if exists "Members update own conversations" on public.conversations;
drop policy if exists "Members delete own conversations" on public.conversations;
create policy "Members view own conversations" on public.conversations for select to authenticated using (auth.uid() = any(member_ids));
create policy "Members create conversations" on public.conversations for insert to authenticated with check (auth.uid() = any(member_ids));
create policy "Members update own conversations" on public.conversations for update to authenticated using (auth.uid() = any(member_ids)) with check (auth.uid() = any(member_ids));
create policy "Members delete own conversations" on public.conversations for delete to authenticated using (auth.uid() = any(member_ids));

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id text not null,
  sender_id uuid not null references auth.users(id) on delete cascade,
  recipient_id uuid references auth.users(id) on delete cascade,
  type text not null default 'text',
  content text default '',
  media_url text,
  duration int default 0,
  reactions jsonb default '{}'::jsonb,
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists messages_conv_idx on public.messages (conversation_id, created_at asc);
alter table public.messages enable row level security;
drop policy if exists "Users view own messages" on public.messages;
drop policy if exists "Users send own messages" on public.messages;
drop policy if exists "Recipients mark messages read" on public.messages;
drop policy if exists "Users delete own conversation messages" on public.messages;
create policy "Users view own messages" on public.messages for select to authenticated using (auth.uid() = sender_id or auth.uid() = recipient_id);
create policy "Users send own messages" on public.messages for insert to authenticated with check (auth.uid() = sender_id);
create policy "Recipients mark messages read" on public.messages for update to authenticated using (auth.uid() = recipient_id or auth.uid() = sender_id);
create policy "Users delete own conversation messages" on public.messages for delete to authenticated using (auth.uid() = sender_id or auth.uid() = recipient_id);

-- 5. LIKES, COMMENTS, FOLLOWS & SAVED POSTS/VIDEOS
create table if not exists public.likes (
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);
alter table public.likes enable row level security;
drop policy if exists "Signed-in view likes" on public.likes;
drop policy if exists "Users toggle own likes" on public.likes;
drop policy if exists "Users remove own likes" on public.likes;
create policy "Signed-in view likes" on public.likes for select to authenticated using (true);
create policy "Users toggle own likes" on public.likes for insert to authenticated with check (auth.uid() = user_id);
create policy "Users remove own likes" on public.likes for delete to authenticated using (auth.uid() = user_id);

create table if not exists public.comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  parent_id uuid references public.comments(id) on delete cascade,
  content text not null,
  author_username text default '',
  author_name text default '',
  created_at timestamptz not null default now()
);
create index if not exists comments_post_idx on public.comments (post_id, created_at asc);
alter table public.comments enable row level security;
drop policy if exists "Signed-in view comments" on public.comments;
drop policy if exists "Users add own comments" on public.comments;
drop policy if exists "Users delete own comments" on public.comments;
create policy "Signed-in view comments" on public.comments for select to authenticated using (true);
create policy "Users add own comments" on public.comments for insert to authenticated with check (auth.uid() = user_id);
create policy "Users delete own comments" on public.comments for delete to authenticated using (auth.uid() = user_id);

create table if not exists public.follows (
  follower_id uuid not null references auth.users(id) on delete cascade,
  following_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (follower_id, following_id)
);
alter table public.follows enable row level security;
drop policy if exists "Signed-in view follows" on public.follows;
drop policy if exists "Users follow as themselves" on public.follows;
drop policy if exists "Users unfollow as themselves" on public.follows;
create policy "Signed-in view follows" on public.follows for select to authenticated using (true);
create policy "Users follow as themselves" on public.follows for insert to authenticated with check (auth.uid() = follower_id);
create policy "Users unfollow as themselves" on public.follows for delete to authenticated using (auth.uid() = follower_id);

create table if not exists public.saved_posts (
  user_id uuid not null references auth.users(id) on delete cascade,
  post_id uuid not null references public.posts(id) on delete cascade,
  collection_id text default 'col_fav',
  created_at timestamptz not null default now(),
  primary key (user_id, post_id)
);
alter table public.saved_posts enable row level security;
drop policy if exists "Users manage own saved posts" on public.saved_posts;
create policy "Users manage own saved posts" on public.saved_posts for all to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

-- 6. NOTIFICATIONS (messages, likes, comments, new followers)
create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  recipient_id uuid not null references auth.users(id) on delete cascade,
  actor_id uuid references auth.users(id) on delete set null,
  type text not null, -- 'message' | 'like' | 'comment' | 'reply' | 'follow'
  description text not null,
  related_post_id uuid references public.posts(id) on delete cascade,
  is_read boolean default false,
  created_at timestamptz not null default now()
);
create index if not exists notif_recipient_idx on public.notifications (recipient_id, created_at desc);
alter table public.notifications enable row level security;
drop policy if exists "Users view own notifications" on public.notifications;
drop policy if exists "Users create notifications" on public.notifications;
drop policy if exists "Users update own notifications" on public.notifications;
create policy "Users view own notifications" on public.notifications for select to authenticated using (auth.uid() = recipient_id);
create policy "Users create notifications" on public.notifications for insert to authenticated with check (auth.uid() = actor_id);
create policy "Users update own notifications" on public.notifications for update to authenticated using (auth.uid() = recipient_id) with check (auth.uid() = recipient_id);

-- 7. SAFETY: BLOCKS & REPORTS
create table if not exists public.blocks (
  blocker_id uuid not null references auth.users(id) on delete cascade,
  blocked_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id)
);
alter table public.blocks enable row level security;
drop policy if exists "Users manage own blocks" on public.blocks;
create policy "Users manage own blocks" on public.blocks for all to authenticated using (auth.uid() = blocker_id) with check (auth.uid() = blocker_id);

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references auth.users(id) on delete cascade,
  target_user_id uuid,
  target_post_id uuid,
  reason text not null,
  details text default '',
  created_at timestamptz not null default now()
);
alter table public.reports enable row level security;
drop policy if exists "Users submit own reports" on public.reports;
drop policy if exists "Users view own reports" on public.reports;
create policy "Users submit own reports" on public.reports for insert to authenticated with check (auth.uid() = reporter_id);
create policy "Users view own reports" on public.reports for select to authenticated using (auth.uid() = reporter_id);

-- 8. ENABLE SUPABASE REALTIME FOR CHAT, NOTIFICATIONS, POSTS, LIKES, COMMENTS & FOLLOWS
do $$ begin alter publication supabase_realtime add table public.messages; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.notifications; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.posts; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.likes; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.comments; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.follows; exception when duplicate_object then null; end $$;

-- 9. LOGIN WITH USERNAME OR EMAIL (safe lookup returning only email for auth sign-in)
create or replace function public.get_email_by_username(p_username text)
returns text
language sql
security definer
set search_path = public, auth
as $$
  select u.email
  from public.profiles p
  join auth.users u on u.id = p.id
  where lower(p.username) = lower(trim(regexp_replace(p_username, '^@', '')))
  limit 1;
$$;
grant execute on function public.get_email_by_username(text) to anon, authenticated;
