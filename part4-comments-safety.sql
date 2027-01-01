-- =========================================================
-- CARBON — PART 4 SQL: COMMENTS & SAFETY (Non-destructive)
-- Paste into Supabase Dashboard → SQL Editor → Run
-- Never deletes any existing data.
-- =========================================================

-- 1. Allow comment owners AND post owners to delete comments on that post
drop policy if exists "Users delete own comments" on public.comments;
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

-- 2. Helper function to enforce blocks server-side (blocked users cannot message you)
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

-- 3. Enforce block check on inserting new messages (keeps DMs private & stops blocked users)
drop policy if exists "Users send own messages" on public.messages;
create policy "Users send own messages" on public.messages
  for insert to authenticated
  with check (
    auth.uid() = sender_id
    and (
      recipient_id is null
      or not public.is_blocked_between(auth.uid(), recipient_id)
    )
  );

-- 4. Ensure reports table & RLS exist (users submit reports; you review them in Supabase Dashboard)
alter table public.reports add column if not exists details text default '';
alter table public.reports enable row level security;
drop policy if exists "Users submit own reports" on public.reports;
drop policy if exists "Users view own reports" on public.reports;
create policy "Users submit own reports" on public.reports
  for insert to authenticated with check (auth.uid() = reporter_id);
create policy "Users view own reports" on public.reports
  for select to authenticated using (auth.uid() = reporter_id);

-- 5. Ensure realtime is enabled for comments & reports
do $$ begin alter publication supabase_realtime add table public.comments; exception when duplicate_object then null; end $$;
