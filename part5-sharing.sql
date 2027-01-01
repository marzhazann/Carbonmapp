-- =========================================================
-- CARBON — PART 5 SQL: SHARING POSTS & REELS (Non-destructive)
-- Paste into Supabase Dashboard → SQL Editor → Run
-- Never deletes any existing data.
-- =========================================================

-- 1. Optional metadata column for referencing shared posts/reels in messages
alter table public.messages add column if not exists shared_post_id uuid references public.posts(id) on delete set null;

-- 2. Keep messages private to chat members (already enforced by RLS)
alter table public.messages enable row level security;
drop policy if exists "Users view own messages" on public.messages;
create policy "Users view own messages" on public.messages
  for select to authenticated
  using (auth.uid() = sender_id or auth.uid() = recipient_id);
