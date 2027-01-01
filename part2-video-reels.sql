-- =========================================================
-- CARBON — PART 2 SQL: VIDEO UPLOAD & REELS (Non-destructive)
-- Paste into Supabase Dashboard → SQL Editor → Run
-- Never deletes any existing data.
-- =========================================================

-- 1. Add media_type and thumbnail_url columns to posts
alter table public.posts add column if not exists media_type text default 'image';
alter table public.posts add column if not exists thumbnail_url text default '';

-- 2. Create/update storage buckets with 50 MB limit (Supabase Free tier max)
--    Fixes bucket mismatch between old SQL (post-images) and app code (posts / avatars).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'posts', 'posts', true, 52428800,
  array['image/jpeg','image/png','image/webp','image/gif','video/mp4','video/quicktime','video/webm','video/x-m4v','audio/webm','audio/mp4','audio/mpeg','audio/ogg']
)
on conflict (id) do update set
  public = true,
  file_size_limit = 52428800,
  allowed_mime_types = array['image/jpeg','image/png','image/webp','image/gif','video/mp4','video/quicktime','video/webm','video/x-m4v','audio/webm','audio/mp4','audio/mpeg','audio/ogg'];

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'post-images', 'post-images', true, 52428800,
  array['image/jpeg','image/png','image/webp','image/gif','video/mp4','video/quicktime','video/webm','video/x-m4v']
)
on conflict (id) do update set
  public = true,
  file_size_limit = 52428800;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'avatars', 'avatars', true, 10485760,
  array['image/jpeg','image/png','image/webp','image/gif']
)
on conflict (id) do update set
  public = true,
  file_size_limit = 10485760;

-- 3. Strict owner-folder RLS on storage.objects for posts & avatars
--    Everyone can view public post media; only owners can upload/update/delete inside their own auth.uid() folder.
drop policy if exists "Public view posts bucket" on storage.objects;
drop policy if exists "Users upload own posts media" on storage.objects;
drop policy if exists "Users update own posts media" on storage.objects;
drop policy if exists "Users delete own posts media" on storage.objects;

create policy "Public view posts bucket" on storage.objects
  for select to public using (bucket_id = 'posts');
create policy "Users upload own posts media" on storage.objects
  for insert to authenticated with check (bucket_id = 'posts' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "Users update own posts media" on storage.objects
  for update to authenticated using (bucket_id = 'posts' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "Users delete own posts media" on storage.objects
  for delete to authenticated using (bucket_id = 'posts' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "Public view avatars bucket" on storage.objects;
drop policy if exists "Users upload own avatars" on storage.objects;
drop policy if exists "Users update own avatars" on storage.objects;
drop policy if exists "Users delete own avatars" on storage.objects;

create policy "Public view avatars bucket" on storage.objects
  for select to public using (bucket_id = 'avatars');
create policy "Users upload own avatars" on storage.objects
  for insert to authenticated with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "Users update own avatars" on storage.objects
  for update to authenticated using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "Users delete own avatars" on storage.objects
  for delete to authenticated using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
