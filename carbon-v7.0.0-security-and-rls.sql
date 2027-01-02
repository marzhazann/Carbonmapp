-- =====================================================================
-- CARBON v7.0.0 — COMPLETE SECURITY, OWNERSHIP & PRIVACY RLS MIGRATION
-- Safe, idempotent, non-destructive.
-- Run in Supabase Dashboard -> SQL Editor -> Run
-- =====================================================================

-- 1. Server-authoritative UTC time RPC (prevents device-clock lock bypass)
CREATE OR REPLACE FUNCTION public.get_server_time()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
AS $$
  SELECT jsonb_build_object(
    'server_time', to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
    'epoch_ms', floor(extract(epoch FROM now()) * 1000)::bigint
  );
$$;
GRANT EXECUTE ON FUNCTION public.get_server_time() TO anon, authenticated;

-- 2. Profiles RLS + Public View (excludes private email column)
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Public profiles are viewable" ON public.profiles;
DROP POLICY IF EXISTS "Public profiles are viewable by everyone" ON public.profiles;
DROP POLICY IF EXISTS "Profiles are viewable by everyone" ON public.profiles;
CREATE POLICY "Public profiles are viewable"
  ON public.profiles FOR SELECT USING (true);

DROP POLICY IF EXISTS "Users insert own profile" ON public.profiles;
DROP POLICY IF EXISTS "Users can insert their own profile" ON public.profiles;
CREATE POLICY "Users insert own profile"
  ON public.profiles FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = id);

DROP POLICY IF EXISTS "Users update own profile" ON public.profiles;
DROP POLICY IF EXISTS "Users can update own profile" ON public.profiles;
CREATE POLICY "Users update own profile"
  ON public.profiles FOR UPDATE TO authenticated
  USING (auth.uid() = id)
  WITH CHECK (auth.uid() = id);

-- Safe view without email for public listing
CREATE OR REPLACE VIEW public.profiles_public AS
SELECT id, username, display_name, full_name, bio, avatar_url, banner_url,
       website, location, is_private, comments_enabled, is_online,
       last_seen_at, created_at, updated_at
FROM public.profiles;
GRANT SELECT ON public.profiles_public TO anon, authenticated;

-- 3. Posts RLS: anyone can view public posts, only owner can insert/update/delete
ALTER TABLE public.posts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Posts are viewable" ON public.posts;
CREATE POLICY "Posts are viewable"
  ON public.posts FOR SELECT USING (true);

DROP POLICY IF EXISTS "Users insert own posts" ON public.posts;
CREATE POLICY "Users insert own posts"
  ON public.posts FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users update own posts" ON public.posts;
CREATE POLICY "Users update own posts"
  ON public.posts FOR UPDATE TO authenticated
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users delete own posts" ON public.posts;
CREATE POLICY "Users delete own posts"
  ON public.posts FOR DELETE TO authenticated
  USING (auth.uid() = user_id);

-- 4. Likes RLS: anyone can read, authenticated users toggle only own likes
ALTER TABLE public.likes ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Likes are viewable" ON public.likes;
CREATE POLICY "Likes are viewable"
  ON public.likes FOR SELECT USING (true);

DROP POLICY IF EXISTS "Users insert own likes" ON public.likes;
CREATE POLICY "Users insert own likes"
  ON public.likes FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users delete own likes" ON public.likes;
CREATE POLICY "Users delete own likes"
  ON public.likes FOR DELETE TO authenticated
  USING (auth.uid() = user_id);

-- 5. Comments RLS: owner or post author can delete
ALTER TABLE public.comments ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Comments are viewable" ON public.comments;
CREATE POLICY "Comments are viewable"
  ON public.comments FOR SELECT USING (true);

DROP POLICY IF EXISTS "Users insert own comments" ON public.comments;
CREATE POLICY "Users insert own comments"
  ON public.comments FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users or post owners delete comments" ON public.comments;
CREATE POLICY "Users or post owners delete comments"
  ON public.comments FOR DELETE TO authenticated
  USING (
    auth.uid() = user_id
    OR EXISTS (
      SELECT 1 FROM public.posts p
      WHERE p.id = comments.post_id AND p.user_id = auth.uid()
    )
  );

-- 6. Saved Posts RLS (private per user)
DO $$
BEGIN
  IF to_regclass('public.saved_posts') IS NOT NULL THEN
    ALTER TABLE public.saved_posts ENABLE ROW LEVEL SECURITY;
    DROP POLICY IF EXISTS "saved_posts_own_select" ON public.saved_posts;
    CREATE POLICY "saved_posts_own_select" ON public.saved_posts FOR SELECT TO authenticated USING (auth.uid() = user_id);
    DROP POLICY IF EXISTS "saved_posts_own_insert" ON public.saved_posts;
    CREATE POLICY "saved_posts_own_insert" ON public.saved_posts FOR INSERT TO authenticated WITH CHECK (auth.uid() = user_id);
    DROP POLICY IF EXISTS "saved_posts_own_delete" ON public.saved_posts;
    CREATE POLICY "saved_posts_own_delete" ON public.saved_posts FOR DELETE TO authenticated USING (auth.uid() = user_id);
  END IF;
END $$;

-- 7. Blocks RLS (private per blocker)
DO $$
BEGIN
  IF to_regclass('public.blocks') IS NOT NULL THEN
    ALTER TABLE public.blocks ENABLE ROW LEVEL SECURITY;
    DROP POLICY IF EXISTS "blocks_own_select" ON public.blocks;
    CREATE POLICY "blocks_own_select" ON public.blocks FOR SELECT TO authenticated USING (auth.uid() = blocker_id);
    DROP POLICY IF EXISTS "blocks_own_insert" ON public.blocks;
    CREATE POLICY "blocks_own_insert" ON public.blocks FOR INSERT TO authenticated WITH CHECK (auth.uid() = blocker_id);
    DROP POLICY IF EXISTS "blocks_own_delete" ON public.blocks;
    CREATE POLICY "blocks_own_delete" ON public.blocks FOR DELETE TO authenticated USING (auth.uid() = blocker_id);
  END IF;
END $$;

-- 8. Content Reports RLS
CREATE TABLE IF NOT EXISTS public.content_reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reporter_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  target_type text NOT NULL,
  target_id text NOT NULL,
  reason text NOT NULL,
  status text NOT NULL DEFAULT 'open',
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.content_reports ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "content_reports_insert_own" ON public.content_reports;
CREATE POLICY "content_reports_insert_own" ON public.content_reports FOR INSERT TO authenticated WITH CHECK (auth.uid() = reporter_id);
DROP POLICY IF EXISTS "content_reports_select_own" ON public.content_reports;
CREATE POLICY "content_reports_select_own" ON public.content_reports FOR SELECT TO authenticated USING (auth.uid() = reporter_id);

-- 9. Prayer Settings RLS
CREATE TABLE IF NOT EXISTS public.prayer_settings (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  city text NOT NULL DEFAULT 'Colombo',
  country text NOT NULL DEFAULT 'Sri Lanka',
  lat double precision NOT NULL DEFAULT 6.9271,
  lng double precision NOT NULL DEFAULT 79.8612,
  method integer NOT NULL DEFAULT 99,
  school integer NOT NULL DEFAULT 0,
  adjustments jsonb NOT NULL DEFAULT '{"Fajr":0,"Dhuhr":0,"Asr":0,"Maghrib":0,"Isha":0}'::jsonb,
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.prayer_settings ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "prayer_settings_own_rw" ON public.prayer_settings;
CREATE POLICY "prayer_settings_own_rw" ON public.prayer_settings FOR ALL USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);
