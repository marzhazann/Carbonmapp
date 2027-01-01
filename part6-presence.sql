-- =========================================================
-- CARBON — PART 6 SQL: ONLINE / OFFLINE PRESENCE (Non-destructive)
-- Paste into Supabase Dashboard → SQL Editor → Run
-- Never deletes any existing data.
-- =========================================================

-- Realtime Presence runs over Supabase WebSockets with zero extra tables required.
-- This script ensures last_seen_at exists for optional audit timestamps and keeps RLS intact.
alter table public.profiles add column if not exists last_seen_at timestamptz default now();
alter table public.profiles enable row level security;
