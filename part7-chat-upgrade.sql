-- =========================================================
-- CARBON — PART 7 SQL: COOL CHAT UPGRADES (Non-destructive)
-- Paste into Supabase Dashboard → SQL Editor → Run
-- Never deletes any existing data.
-- =========================================================

-- 1. Ensure reactions jsonb and reply_to_id exist on messages
alter table public.messages add column if not exists reactions jsonb default '{}'::jsonb;
alter table public.messages add column if not exists reply_to_id uuid references public.messages(id) on delete set null;

-- 2. Keep message updates (reactions / read receipts) restricted to conversation participants
alter table public.messages enable row level security;
drop policy if exists "Recipients mark messages read" on public.messages;
create policy "Recipients mark messages read" on public.messages
  for update to authenticated
  using (auth.uid() = recipient_id or auth.uid() = sender_id);

-- 3. Ensure realtime is enabled for messages
do $$ begin alter publication supabase_realtime add table public.messages; exception when duplicate_object then null; end $$;
