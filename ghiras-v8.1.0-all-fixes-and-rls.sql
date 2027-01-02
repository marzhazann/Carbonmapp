-- =====================================================================
-- GHIRAS (CARBON) v8.1.0 — CONSOLIDATED FIXES & ROW LEVEL SECURITY SQL
-- Safe, idempotent, non-destructive.
-- Run in Supabase Dashboard -> SQL Editor -> Run
--
-- What this script does:
-- 1. Ensures public.profiles has required columns + unique lowercase username
-- 2. Creates public.profiles_public view (no private email exposed)
-- 3. Ensures public.user_settings exists with strict own-row RLS
-- 4. Enables RLS on every app table so users edit only their own data
--    and only chat members can read/send their messages
-- 5. Enables Realtime publication for follows, comments, messages, likes, posts
-- 6. Does NOT delete any existing user data or disable RLS
-- =====================================================================

-- 1. Server-authoritative UTC time RPC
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

-- 2. Profiles columns, unique username index & safe public view
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS email text;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS display_name text DEFAULT '';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS full_name text DEFAULT '';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS bio text DEFAULT '';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS avatar_url text DEFAULT '';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS banner_url text DEFAULT '';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS website text DEFAULT '';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS location text DEFAULT '';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS gender text;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS allow_messages_from text DEFAULT 'followers';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS is_private boolean NOT NULL DEFAULT false;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS comments_enabled boolean NOT NULL DEFAULT false;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS is_online boolean NOT NULL DEFAULT false;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS last_seen_at timestamptz DEFAULT now();
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS created_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now();

-- Clean up any conflicting allow_messages_from check constraint
DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT c.conname
    FROM pg_constraint c
    JOIN pg_class t ON t.oid = c.conrelid
    JOIN pg_namespace n ON n.oid = t.relnamespace
    WHERE n.nspname = 'public' AND t.relname = 'profiles' AND c.contype = 'c'
      AND pg_get_constraintdef(c.oid) ILIKE '%allow_messages_from%'
  LOOP
    EXECUTE format('ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS %I', r.conname);
  END LOOP;
END $$;

ALTER TABLE public.profiles
  ADD CONSTRAINT profiles_allow_messages_from_check
  CHECK (allow_messages_from IS NULL OR allow_messages_from IN ('everyone','following','followers','women_only','men_only','none'));

-- Case-insensitive unique username index (skips with notice if duplicates exist)
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM public.profiles
    WHERE username IS NOT NULL AND trim(username) <> ''
    GROUP BY lower(username) HAVING count(*) > 1
  ) THEN
    RAISE NOTICE 'Duplicate usernames detected; resolve manually then re-run to create unique index.';
  ELSE
    CREATE UNIQUE INDEX IF NOT EXISTS profiles_username_lower_uidx
      ON public.profiles (lower(username))
      WHERE username IS NOT NULL AND trim(username) <> '';
  END IF;
END $$;

-- Profiles RLS
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public profiles are viewable" ON public.profiles;
DROP POLICY IF EXISTS "Public profiles are viewable by everyone" ON public.profiles;
DROP POLICY IF EXISTS "Profiles are viewable by everyone" ON public.profiles;
CREATE POLICY "Public profiles are viewable" ON public.profiles FOR SELECT USING (true);

DROP POLICY IF EXISTS "Users insert own profile" ON public.profiles;
DROP POLICY IF EXISTS "Users can insert their own profile" ON public.profiles;
CREATE POLICY "Users insert own profile" ON public.profiles FOR INSERT TO authenticated WITH CHECK (auth.uid() = id);

DROP POLICY IF EXISTS "Users update own profile" ON public.profiles;
DROP POLICY IF EXISTS "Users can update own profile" ON public.profiles;
CREATE POLICY "Users update own profile" ON public.profiles FOR UPDATE TO authenticated USING (auth.uid() = id) WITH CHECK (auth.uid() = id);

-- Safe public view (excludes email)
CREATE OR REPLACE VIEW public.profiles_public AS
SELECT id, username, display_name, full_name, bio, avatar_url, banner_url,
       website, location, is_private, comments_enabled, is_online,
       last_seen_at, created_at, updated_at
FROM public.profiles;
GRANT SELECT ON public.profiles_public TO anon, authenticated;

-- 3. User Settings table (was missing from prior SQL files)
CREATE TABLE IF NOT EXISTS public.user_settings (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  settings jsonb NOT NULL DEFAULT '{}'::jsonb,
  inner_circles jsonb NOT NULL DEFAULT '[]'::jsonb,
  prayer_settings jsonb NOT NULL DEFAULT '{}'::jsonb,
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.user_settings ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "user_settings_own_rw" ON public.user_settings;
CREATE POLICY "user_settings_own_rw" ON public.user_settings
  FOR ALL TO authenticated
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

-- 4. Posts RLS
ALTER TABLE public.posts ADD COLUMN IF NOT EXISTS media_type text DEFAULT 'image';
ALTER TABLE public.posts ADD COLUMN IF NOT EXISTS thumbnail_url text DEFAULT '';
ALTER TABLE public.posts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Posts are viewable" ON public.posts;
CREATE POLICY "Posts are viewable" ON public.posts FOR SELECT USING (true);
DROP POLICY IF EXISTS "Users insert own posts" ON public.posts;
CREATE POLICY "Users insert own posts" ON public.posts FOR INSERT TO authenticated WITH CHECK (auth.uid() = user_id);
DROP POLICY IF EXISTS "Users update own posts" ON public.posts;
CREATE POLICY "Users update own posts" ON public.posts FOR UPDATE TO authenticated USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);
DROP POLICY IF EXISTS "Users delete own posts" ON public.posts;
CREATE POLICY "Users delete own posts" ON public.posts FOR DELETE TO authenticated USING (auth.uid() = user_id);

-- 5. Follows RLS
ALTER TABLE public.follows ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Follows are viewable" ON public.follows;
CREATE POLICY "Follows are viewable" ON public.follows FOR SELECT USING (true);
DROP POLICY IF EXISTS "Users follow as themselves" ON public.follows;
CREATE POLICY "Users follow as themselves" ON public.follows FOR INSERT TO authenticated WITH CHECK (auth.uid() = follower_id);
DROP POLICY IF EXISTS "Users unfollow as themselves" ON public.follows;
CREATE POLICY "Users unfollow as themselves" ON public.follows FOR DELETE TO authenticated USING (auth.uid() = follower_id);

-- 6. Likes RLS
ALTER TABLE public.likes ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Likes are viewable" ON public.likes;
CREATE POLICY "Likes are viewable" ON public.likes FOR SELECT USING (true);
DROP POLICY IF EXISTS "Users insert own likes" ON public.likes;
CREATE POLICY "Users insert own likes" ON public.likes FOR INSERT TO authenticated WITH CHECK (auth.uid() = user_id);
DROP POLICY IF EXISTS "Users delete own likes" ON public.likes;
CREATE POLICY "Users delete own likes" ON public.likes FOR DELETE TO authenticated USING (auth.uid() = user_id);

-- 7. Comments RLS
ALTER TABLE public.comments ADD COLUMN IF NOT EXISTS author_username text DEFAULT '';
ALTER TABLE public.comments ADD COLUMN IF NOT EXISTS author_name text DEFAULT '';
ALTER TABLE public.comments ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Comments are viewable" ON public.comments;
CREATE POLICY "Comments are viewable" ON public.comments FOR SELECT USING (true);
DROP POLICY IF EXISTS "Users insert own comments" ON public.comments;
CREATE POLICY "Users insert own comments" ON public.comments FOR INSERT TO authenticated WITH CHECK (auth.uid() = user_id);
DROP POLICY IF EXISTS "Users or post owners delete comments" ON public.comments;
CREATE POLICY "Users or post owners delete comments" ON public.comments FOR DELETE TO authenticated
  USING (
    auth.uid() = user_id
    OR EXISTS (SELECT 1 FROM public.posts p WHERE p.id = comments.post_id AND p.user_id = auth.uid())
  );

-- 8. Block helper + Messages RLS (only chat members can read/send)
CREATE OR REPLACE FUNCTION public.is_blocked_between(p_a uuid, p_b uuid)
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.blocks b
    WHERE (b.blocker_id = p_a AND b.blocked_id = p_b)
       OR (b.blocker_id = p_b AND b.blocked_id = p_a)
  );
$$;
GRANT EXECUTE ON FUNCTION public.is_blocked_between(uuid, uuid) TO authenticated;

ALTER TABLE public.messages ADD COLUMN IF NOT EXISTS shared_post_id uuid REFERENCES public.posts(id) ON DELETE SET NULL;
ALTER TABLE public.messages ADD COLUMN IF NOT EXISTS reactions jsonb DEFAULT '{}'::jsonb;
ALTER TABLE public.messages ADD COLUMN IF NOT EXISTS reply_to_id uuid REFERENCES public.messages(id) ON DELETE SET NULL;
ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users view own messages" ON public.messages;
CREATE POLICY "Users view own messages" ON public.messages FOR SELECT TO authenticated
  USING (auth.uid() = sender_id OR auth.uid() = recipient_id);

DROP POLICY IF EXISTS "Users send own messages" ON public.messages;
CREATE POLICY "Users send own messages" ON public.messages FOR INSERT TO authenticated
  WITH CHECK (
    auth.uid() = sender_id
    AND (recipient_id IS NULL OR NOT public.is_blocked_between(auth.uid(), recipient_id))
  );

DROP POLICY IF EXISTS "Recipients mark messages read" ON public.messages;
CREATE POLICY "Recipients mark messages read" ON public.messages FOR UPDATE TO authenticated
  USING (auth.uid() = recipient_id OR auth.uid() = sender_id);

-- 9. Optional tables: enable RLS safely if they exist
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['saved_posts','blocks','notifications','stories','content_reports','prayer_settings','quran_bookmarks','quran_notes','ayah_reflections','salah_logs','ramadan_logs']
  LOOP
    IF to_regclass('public.' || t) IS NOT NULL THEN
      EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    END IF;
  END LOOP;
END $$;

-- 10. Realtime publication (safe if already enabled)
DO $$ BEGIN ALTER PUBLICATION supabase_realtime ADD TABLE public.follows; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN ALTER PUBLICATION supabase_realtime ADD TABLE public.comments; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN ALTER PUBLICATION supabase_realtime ADD TABLE public.messages; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN ALTER PUBLICATION supabase_realtime ADD TABLE public.likes; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN ALTER PUBLICATION supabase_realtime ADD TABLE public.posts; EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- 11. Sanity check: should return 0 rows (no duplicate usernames)
SELECT lower(username) AS normalized_username, count(*) AS duplicate_count
FROM public.profiles
WHERE username IS NOT NULL AND trim(username) <> ''
GROUP BY lower(username)
HAVING count(*) > 1;
