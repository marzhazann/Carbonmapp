-- ============================================================================
-- CARBON v6.6.0 Complete Upgrade SQL
-- Includes v6.4.0 + v6.5.0 + v6.6.0 (comments_enabled default false)
-- Run in Supabase Dashboard -> SQL Editor. Safe & idempotent (re-runnable).
-- ============================================================================

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS gender text
    CHECK (gender IN ('male', 'female'));

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS allow_messages_from text
    CHECK (allow_messages_from IN ('women_only', 'men_only', 'followers', 'none'));

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS is_private boolean NOT NULL DEFAULT false;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS comments_enabled boolean NOT NULL DEFAULT false;

UPDATE public.profiles
SET allow_messages_from = CASE
  WHEN gender = 'female' THEN 'women_only'
  WHEN gender = 'male' THEN 'men_only'
  ELSE 'followers'
END
WHERE allow_messages_from IS NULL OR allow_messages_from = 'everyone';

ALTER TABLE public.follows
  ADD COLUMN IF NOT EXISTS status text NOT NULL DEFAULT 'accepted'
    CHECK (status IN ('accepted', 'pending'));

CREATE INDEX IF NOT EXISTS idx_follows_following_status
  ON public.follows (following_id, status);
