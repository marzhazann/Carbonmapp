-- ============================================================================
-- CARBON v6.4.0 Upgrade — Gender & Privacy Messaging Columns
-- Run in Supabase Dashboard -> SQL Editor AFTER previous upgrades.
-- Safe & idempotent (re-runnable).
-- ============================================================================

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS gender text
    CHECK (gender IN ('male', 'female'));

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS allow_messages_from text
    CHECK (allow_messages_from IN ('women_only', 'men_only', 'followers', 'none'));

-- Default existing accounts away from 'everyone' based on gender if already set
UPDATE public.profiles
SET allow_messages_from = CASE
  WHEN gender = 'female' THEN 'women_only'
  WHEN gender = 'male' THEN 'men_only'
  ELSE 'followers'
END
WHERE allow_messages_from IS NULL OR allow_messages_from = 'everyone';
