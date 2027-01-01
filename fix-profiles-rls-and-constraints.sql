-- =====================================================================
-- CARBON — COMPLETE PROFILES REGISTRATION & RLS FIX
-- Safe, idempotent, non-destructive.
-- Run in Supabase Dashboard → SQL Editor → Run
--
-- Fixes:
-- 1. Missing INSERT RLS policy on public.profiles (42501 RLS error)
-- 2. Conflicting CHECK constraints on allow_messages_from (23514 error)
-- 3. Ensures required/optional profile columns exist (email, created_at, etc.)
-- 4. Ensures secure RLS: authenticated users create/update only own profile
-- 5. Ensures case-insensitive unique username index (if no duplicates exist)
-- 6. Does NOT delete existing user data, disable RLS, or add conflicting triggers
-- =====================================================================

-- 1. Ensure all required and optional profile columns exist
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS email text;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS username text;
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

-- 2. Backfill missing email values safely from auth.users (non-destructive)
UPDATE public.profiles p
SET email = lower(u.email)
FROM auth.users u
WHERE p.id = u.id
  AND (p.email IS NULL OR trim(p.email) = '')
  AND u.email IS NOT NULL;

-- 3. Fix conflicting CHECK constraints on allow_messages_from and gender
-- carbon-islamic-upgrade.sql allowed ('everyone','following','followers','none')
-- while v6.4.0–v6.6.0 expected ('women_only','men_only','followers','none').
-- Dropping old CHECK constraints on allow_messages_from prevents error 23514.
DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT c.conname
    FROM pg_constraint c
    JOIN pg_class t ON t.oid = c.conrelid
    JOIN pg_namespace n ON n.oid = t.relnamespace
    WHERE n.nspname = 'public'
      AND t.relname = 'profiles'
      AND c.contype = 'c'
      AND pg_get_constraintdef(c.oid) ILIKE '%allow_messages_from%'
  LOOP
    EXECUTE format('ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS %I', r.conname);
  END LOOP;
END $$;

ALTER TABLE public.profiles
  ADD CONSTRAINT profiles_allow_messages_from_check
  CHECK (
    allow_messages_from IS NULL
    OR allow_messages_from IN ('everyone', 'following', 'followers', 'women_only', 'men_only', 'none')
  );

DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT c.conname
    FROM pg_constraint c
    JOIN pg_class t ON t.oid = c.conrelid
    JOIN pg_namespace n ON n.oid = t.relnamespace
    WHERE n.nspname = 'public'
      AND t.relname = 'profiles'
      AND c.contype = 'c'
      AND pg_get_constraintdef(c.oid) ILIKE '%gender%'
  LOOP
    EXECUTE format('ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS %I', r.conname);
  END LOOP;
END $$;

ALTER TABLE public.profiles
  ADD CONSTRAINT profiles_gender_check
  CHECK (gender IS NULL OR gender IN ('male', 'female'));

-- 4. Enable and configure secure Row Level Security (RLS) on public.profiles
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

-- Drop duplicate/legacy profile policies to avoid conflicting rules
DROP POLICY IF EXISTS "Public profiles are viewable" ON public.profiles;
DROP POLICY IF EXISTS "Public profiles are viewable by everyone" ON public.profiles;
DROP POLICY IF EXISTS "Profiles are viewable by everyone" ON public.profiles;
DROP POLICY IF EXISTS "Users can insert their own profile" ON public.profiles;
DROP POLICY IF EXISTS "Users insert own profile" ON public.profiles;
DROP POLICY IF EXISTS "Users can update own profile" ON public.profiles;
DROP POLICY IF EXISTS "Users update own profile" ON public.profiles;

-- Social visibility: anyone can read public profile metadata
CREATE POLICY "Public profiles are viewable"
  ON public.profiles
  FOR SELECT
  USING (true);

-- Authenticated users can insert ONLY their own profile row (id = auth.uid())
CREATE POLICY "Users insert own profile"
  ON public.profiles
  FOR INSERT
  TO authenticated
  WITH CHECK (auth.uid() = id);

-- Authenticated users can update ONLY their own profile row (id = auth.uid())
CREATE POLICY "Users update own profile"
  ON public.profiles
  FOR UPDATE
  TO authenticated
  USING (auth.uid() = id)
  WITH CHECK (auth.uid() = id);

-- 5. Case-insensitive unique username index (safe — skips if duplicates exist)
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM public.profiles
    WHERE username IS NOT NULL AND trim(username) <> ''
    GROUP BY lower(username)
    HAVING count(*) > 1
  ) THEN
    RAISE NOTICE 'Duplicate usernames detected; resolve manually then re-run to create profiles_username_lower_uidx.';
  ELSE
    CREATE UNIQUE INDEX IF NOT EXISTS profiles_username_lower_uidx
      ON public.profiles (lower(username))
      WHERE username IS NOT NULL AND trim(username) <> '';
  END IF;
END $$;

-- 6. Diagnostic checks (read-only output in SQL Editor Results tab)
SELECT policyname, cmd, roles, qual, with_check
FROM pg_policies
WHERE schemaname = 'public' AND tablename = 'profiles'
ORDER BY cmd, policyname;

SELECT conname, contype, pg_get_constraintdef(oid) AS definition
FROM pg_constraint
WHERE conrelid = 'public.profiles'::regclass
ORDER BY contype, conname;

SELECT tgname, tgrelid::regclass AS table_name, tgfoid::regproc AS function_name
FROM pg_trigger
WHERE tgrelid IN ('public.profiles'::regclass, 'auth.users'::regclass)
  AND NOT tgisinternal
ORDER BY table_name, tgname;
