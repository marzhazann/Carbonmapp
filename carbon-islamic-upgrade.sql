-- ============================================================================
-- CARBON Islamic Upgrade (v5.0.0) — Complete SQL Migration (Steps 3 to 8)
-- Run in Supabase Dashboard -> SQL Editor
-- Idempotent (safe to re-run). Uses Row Level Security (RLS) on EVERY table.
-- ZERO Supabase Storage buckets are created (all media stays on Cloudinary).
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. SAFE PROFILE EXTENSIONS (Step 7 Safety + Scholar Roles + DM Privacy)
-- ----------------------------------------------------------------------------
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS role text NOT NULL DEFAULT 'user'
    CHECK (role IN ('user', 'moderator', 'admin')),
  ADD COLUMN IF NOT EXISTS is_verified_scholar boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS allow_messages_from text NOT NULL DEFAULT 'everyone'
    CHECK (allow_messages_from IN ('everyone', 'following', 'followers', 'none')),
  ADD COLUMN IF NOT EXISTS prayer_city text,
  ADD COLUMN IF NOT EXISTS prayer_country text,
  ADD COLUMN IF NOT EXISTS prayer_method integer DEFAULT 2,
  ADD COLUMN IF NOT EXISTS prayer_school integer DEFAULT 0;

-- Trigger: ONLY an admin can grant Verified Scholar or change role
CREATE OR REPLACE FUNCTION public.enforce_profile_admin_fields()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  caller_role text;
BEGIN
  IF (NEW.is_verified_scholar IS DISTINCT FROM OLD.is_verified_scholar)
     OR (NEW.role IS DISTINCT FROM OLD.role) THEN
    SELECT role INTO caller_role FROM public.profiles WHERE id = auth.uid();
    -- Allow SQL editor / service_role (auth.uid() is null) or admin users
    IF auth.uid() IS NOT NULL AND COALESCE(caller_role, 'user') <> 'admin' THEN
      RAISE EXCEPTION 'Only an admin can change roles or the Verified Scholar badge.';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_enforce_profile_admin_fields ON public.profiles;
CREATE TRIGGER trg_enforce_profile_admin_fields
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_profile_admin_fields();

-- ----------------------------------------------------------------------------
-- 1. STEP 3: QURAN BOOKMARKS & DAILY AYAH REFLECTIONS
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.quran_bookmarks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  surah_number integer NOT NULL CHECK (surah_number BETWEEN 1 AND 114),
  ayah_number integer NOT NULL CHECK (ayah_number >= 1),
  surah_name text,
  translation_key text DEFAULT 'en.sahih',
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, surah_number, ayah_number)
);

ALTER TABLE public.quran_bookmarks ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "quran_bookmarks_select_own" ON public.quran_bookmarks;
CREATE POLICY "quran_bookmarks_select_own" ON public.quran_bookmarks
  FOR SELECT USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "quran_bookmarks_insert_own" ON public.quran_bookmarks;
CREATE POLICY "quran_bookmarks_insert_own" ON public.quran_bookmarks
  FOR INSERT WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "quran_bookmarks_delete_own" ON public.quran_bookmarks;
CREATE POLICY "quran_bookmarks_delete_own" ON public.quran_bookmarks
  FOR DELETE USING (auth.uid() = user_id);

CREATE TABLE IF NOT EXISTS public.ayah_reflections (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  surah_number integer NOT NULL CHECK (surah_number BETWEEN 1 AND 114),
  ayah_number integer NOT NULL CHECK (ayah_number >= 1),
  ayah_date date NOT NULL DEFAULT CURRENT_DATE,
  reflection text NOT NULL CHECK (char_length(trim(reflection)) BETWEEN 1 AND 1200),
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.ayah_reflections ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "ayah_reflections_select_all" ON public.ayah_reflections;
CREATE POLICY "ayah_reflections_select_all" ON public.ayah_reflections
  FOR SELECT USING (true);

DROP POLICY IF EXISTS "ayah_reflections_insert_own" ON public.ayah_reflections;
CREATE POLICY "ayah_reflections_insert_own" ON public.ayah_reflections
  FOR INSERT WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "ayah_reflections_delete_own" ON public.ayah_reflections;
CREATE POLICY "ayah_reflections_delete_own" ON public.ayah_reflections
  FOR DELETE USING (auth.uid() = user_id);

-- ----------------------------------------------------------------------------
-- 2. STEP 4: KHATM CIRCLES (30 Juz, DB lock stops duplicates, multi-round)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.khatm_circles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title text NOT NULL CHECK (char_length(trim(title)) BETWEEN 2 AND 100),
  description text DEFAULT '',
  creator_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  invite_code text NOT NULL UNIQUE DEFAULT upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)),
  current_round integer NOT NULL DEFAULT 1 CHECK (current_round >= 1),
  target_date date,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.khatm_members (
  circle_id uuid NOT NULL REFERENCES public.khatm_circles(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  joined_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (circle_id, user_id)
);

CREATE TABLE IF NOT EXISTS public.khatm_juz (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  circle_id uuid NOT NULL REFERENCES public.khatm_circles(id) ON DELETE CASCADE,
  round_number integer NOT NULL DEFAULT 1 CHECK (round_number >= 1),
  juz_number integer NOT NULL CHECK (juz_number BETWEEN 1 AND 30),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'taken' CHECK (status IN ('taken', 'done')),
  taken_at timestamptz NOT NULL DEFAULT now(),
  completed_at timestamptz,
  -- CRITICAL: Database guarantees two people CANNOT take the same juz in the same round
  UNIQUE (circle_id, round_number, juz_number)
);

ALTER TABLE public.khatm_circles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.khatm_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.khatm_juz ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "khatm_circles_select_all" ON public.khatm_circles;
CREATE POLICY "khatm_circles_select_all" ON public.khatm_circles
  FOR SELECT USING (true);

DROP POLICY IF EXISTS "khatm_circles_insert_auth" ON public.khatm_circles;
CREATE POLICY "khatm_circles_insert_auth" ON public.khatm_circles
  FOR INSERT WITH CHECK (auth.uid() = creator_id);

DROP POLICY IF EXISTS "khatm_circles_update_creator" ON public.khatm_circles;
CREATE POLICY "khatm_circles_update_creator" ON public.khatm_circles
  FOR UPDATE USING (auth.uid() = creator_id);

DROP POLICY IF EXISTS "khatm_members_select_all" ON public.khatm_members;
CREATE POLICY "khatm_members_select_all" ON public.khatm_members
  FOR SELECT USING (true);

DROP POLICY IF EXISTS "khatm_members_insert_self" ON public.khatm_members;
CREATE POLICY "khatm_members_insert_self" ON public.khatm_members
  FOR INSERT WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "khatm_juz_select_all" ON public.khatm_juz;
CREATE POLICY "khatm_juz_select_all" ON public.khatm_juz
  FOR SELECT USING (true);

DROP POLICY IF EXISTS "khatm_juz_insert_self" ON public.khatm_juz;
CREATE POLICY "khatm_juz_insert_self" ON public.khatm_juz
  FOR INSERT WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "khatm_juz_update_self" ON public.khatm_juz;
CREATE POLICY "khatm_juz_update_self" ON public.khatm_juz
  FOR UPDATE USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "khatm_juz_delete_self" ON public.khatm_juz;
CREATE POLICY "khatm_juz_delete_self" ON public.khatm_juz
  FOR DELETE USING (auth.uid() = user_id);

-- Atomic RPC: Claim a juz (raises unique violation if already taken)
CREATE OR REPLACE FUNCTION public.claim_khatm_juz(p_circle_id uuid, p_juz_number integer)
RETURNS public.khatm_juz
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_round integer;
  v_row public.khatm_juz;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;
  SELECT current_round INTO v_round FROM public.khatm_circles WHERE id = p_circle_id FOR SHARE;
  IF v_round IS NULL THEN
    RAISE EXCEPTION 'Khatm circle not found';
  END IF;
  INSERT INTO public.khatm_members (circle_id, user_id)
  VALUES (p_circle_id, auth.uid())
  ON CONFLICT DO NOTHING;

  INSERT INTO public.khatm_juz (circle_id, round_number, juz_number, user_id, status)
  VALUES (p_circle_id, v_round, p_juz_number, auth.uid(), 'taken')
  RETURNING * INTO v_row;
  RETURN v_row;
END;
$$;

-- Atomic RPC: Mark juz done; if all 30 are done, automatically start next round
CREATE OR REPLACE FUNCTION public.complete_khatm_juz(p_circle_id uuid, p_juz_number integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_round integer;
  v_done integer;
  v_new_round boolean := false;
BEGIN
  SELECT current_round INTO v_round FROM public.khatm_circles WHERE id = p_circle_id FOR UPDATE;
  UPDATE public.khatm_juz
     SET status = 'done', completed_at = now()
   WHERE circle_id = p_circle_id
     AND round_number = v_round
     AND juz_number = p_juz_number
     AND user_id = auth.uid();

  IF NOT FOUND THEN
    RAISE EXCEPTION 'You have not claimed this juz in the current round';
  END IF;

  SELECT count(*) INTO v_done
    FROM public.khatm_juz
   WHERE circle_id = p_circle_id
     AND round_number = v_round
     AND status = 'done';

  IF v_done >= 30 THEN
    UPDATE public.khatm_circles
       SET current_round = current_round + 1
     WHERE id = p_circle_id;
    v_new_round := true;
    v_round := v_round + 1;
  END IF;

  RETURN jsonb_build_object('done_count', v_done, 'started_new_round', v_new_round, 'current_round', v_round);
END;
$$;

-- ----------------------------------------------------------------------------
-- 3. STEP 5: DUA REQUESTS (DB-Enforced Anonymity & Private Requester Counts)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.dua_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  author_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  body text NOT NULL CHECK (char_length(trim(body)) BETWEEN 3 AND 1000),
  is_anonymous boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.dua_responses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  dua_id uuid NOT NULL REFERENCES public.dua_requests(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('ameen', 'made_dua')),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (dua_id, user_id, kind)
);

ALTER TABLE public.dua_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.dua_responses ENABLE ROW LEVEL SECURITY;

-- CRITICAL: Direct SELECT on base table ONLY allows the author to see their own rows.
-- Everyone else MUST read from dua_requests_public view, which hides author_id when is_anonymous = true.
DROP POLICY IF EXISTS "dua_requests_select_author_only" ON public.dua_requests;
CREATE POLICY "dua_requests_select_author_only" ON public.dua_requests
  FOR SELECT USING (auth.uid() = author_id);

DROP POLICY IF EXISTS "dua_requests_insert_own" ON public.dua_requests;
CREATE POLICY "dua_requests_insert_own" ON public.dua_requests
  FOR INSERT WITH CHECK (auth.uid() = author_id);

DROP POLICY IF EXISTS "dua_requests_delete_own" ON public.dua_requests;
CREATE POLICY "dua_requests_delete_own" ON public.dua_requests
  FOR DELETE USING (auth.uid() = author_id);

-- Public safe view: NEVER exposes author_id when is_anonymous = true
CREATE OR REPLACE VIEW public.dua_requests_public AS
SELECT
  d.id,
  d.body,
  d.is_anonymous,
  d.created_at,
  CASE WHEN d.is_anonymous THEN NULL ELSE d.author_id END AS author_id,
  CASE WHEN d.is_anonymous THEN 'Anonymous' ELSE COALESCE(p.display_name, p.username, 'Member') END AS author_name,
  CASE WHEN d.is_anonymous THEN NULL ELSE p.username END AS author_username,
  (d.author_id = auth.uid()) AS is_mine
FROM public.dua_requests d
LEFT JOIN public.profiles p ON p.id = d.author_id;

GRANT SELECT ON public.dua_requests_public TO anon, authenticated;

-- Only requester sees counts; users only see their own response rows
DROP POLICY IF EXISTS "dua_responses_select_own" ON public.dua_responses;
CREATE POLICY "dua_responses_select_own" ON public.dua_responses
  FOR SELECT USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "dua_responses_insert_own" ON public.dua_responses;
CREATE POLICY "dua_responses_insert_own" ON public.dua_responses
  FOR INSERT WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "dua_responses_delete_own" ON public.dua_responses;
CREATE POLICY "dua_responses_delete_own" ON public.dua_responses
  FOR DELETE USING (auth.uid() = user_id);

-- RPC: Return counts ONLY if caller is the author of the dua request
CREATE OR REPLACE FUNCTION public.get_my_dua_counts(p_dua_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_author uuid;
  v_ameen integer;
  v_made integer;
BEGIN
  SELECT author_id INTO v_author FROM public.dua_requests WHERE id = p_dua_id;
  IF v_author IS NULL OR v_author <> auth.uid() THEN
    RETURN NULL;
  END IF;
  SELECT
    count(*) FILTER (WHERE kind = 'ameen'),
    count(*) FILTER (WHERE kind = 'made_dua')
  INTO v_ameen, v_made
  FROM public.dua_responses
  WHERE dua_id = p_dua_id;
  RETURN jsonb_build_object('ameen_count', COALESCE(v_ameen, 0), 'made_dua_count', COALESCE(v_made, 0));
END;
$$;

-- ----------------------------------------------------------------------------
-- 4. STEP 7: HADITH POST FIELDS, REPORTS, BLOCKS & SCHOLAR-ONLY FIQH RULINGS
-- ----------------------------------------------------------------------------
ALTER TABLE public.posts
  ADD COLUMN IF NOT EXISTS content_kind text NOT NULL DEFAULT 'post'
    CHECK (content_kind IN ('post', 'reel', 'hadith')),
  ADD COLUMN IF NOT EXISTS hadith_collection text,
  ADD COLUMN IF NOT EXISTS hadith_number text,
  ADD COLUMN IF NOT EXISTS hadith_grade text,
  ADD COLUMN IF NOT EXISTS hadith_verified boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS hadith_verified_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS hadith_verified_at timestamptz;

-- Require collection, number & grade whenever content_kind = 'hadith'
ALTER TABLE public.posts DROP CONSTRAINT IF EXISTS chk_hadith_required_fields;
ALTER TABLE public.posts ADD CONSTRAINT chk_hadith_required_fields CHECK (
  content_kind <> 'hadith'
  OR (
    NULLIF(trim(COALESCE(hadith_collection, '')), '') IS NOT NULL
    AND NULLIF(trim(COALESCE(hadith_number, '')), '') IS NOT NULL
    AND NULLIF(trim(COALESCE(hadith_grade, '')), '') IS NOT NULL
  )
);

CREATE TABLE IF NOT EXISTS public.content_reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reporter_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  target_type text NOT NULL CHECK (target_type IN ('post', 'profile', 'chat', 'dua', 'group_post')),
  target_id text NOT NULL,
  reason text NOT NULL CHECK (char_length(trim(reason)) BETWEEN 3 AND 500),
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'reviewed', 'dismissed')),
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.content_reports ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "content_reports_insert_own" ON public.content_reports;
CREATE POLICY "content_reports_insert_own" ON public.content_reports
  FOR INSERT WITH CHECK (auth.uid() = reporter_id);

DROP POLICY IF EXISTS "content_reports_select_mod_or_own" ON public.content_reports;
CREATE POLICY "content_reports_select_mod_or_own" ON public.content_reports
  FOR SELECT USING (
    auth.uid() = reporter_id
    OR EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = auth.uid() AND p.role IN ('moderator', 'admin'))
  );

-- Fiqh / Religious Rulings: anyone can ask, ONLY verified scholars can answer
CREATE TABLE IF NOT EXISTS public.fiqh_questions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  asker_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  question text NOT NULL CHECK (char_length(trim(question)) BETWEEN 10 AND 1200),
  topic text DEFAULT 'General',
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.fiqh_answers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  question_id uuid NOT NULL REFERENCES public.fiqh_questions(id) ON DELETE CASCADE,
  scholar_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  answer text NOT NULL CHECK (char_length(trim(answer)) BETWEEN 10 AND 3000),
  sources text DEFAULT '',
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.fiqh_questions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fiqh_answers ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "fiqh_questions_select_all" ON public.fiqh_questions;
CREATE POLICY "fiqh_questions_select_all" ON public.fiqh_questions FOR SELECT USING (true);

DROP POLICY IF EXISTS "fiqh_questions_insert_own" ON public.fiqh_questions;
CREATE POLICY "fiqh_questions_insert_own" ON public.fiqh_questions FOR INSERT WITH CHECK (auth.uid() = asker_id);

DROP POLICY IF EXISTS "fiqh_answers_select_all" ON public.fiqh_answers;
CREATE POLICY "fiqh_answers_select_all" ON public.fiqh_answers FOR SELECT USING (true);

-- CRITICAL: Only Verified Scholars may insert a Fiqh ruling answer
DROP POLICY IF EXISTS "fiqh_answers_insert_verified_scholar_only" ON public.fiqh_answers;
CREATE POLICY "fiqh_answers_insert_verified_scholar_only" ON public.fiqh_answers
  FOR INSERT WITH CHECK (
    auth.uid() = scholar_id
    AND EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = auth.uid() AND p.is_verified_scholar = true
    )
  );

-- ----------------------------------------------------------------------------
-- 5. STEP 8: COMMUNITY — SISTERS/BROTHERS GROUPS & MOSQUE PAGES
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.community_groups (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL CHECK (char_length(trim(name)) BETWEEN 2 AND 100),
  description text DEFAULT '',
  gender_scope text NOT NULL CHECK (gender_scope IN ('sisters', 'brothers')),
  admin_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.community_group_members (
  group_id uuid NOT NULL REFERENCES public.community_groups(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
  requested_at timestamptz NOT NULL DEFAULT now(),
  reviewed_at timestamptz,
  PRIMARY KEY (group_id, user_id)
);

CREATE TABLE IF NOT EXISTS public.community_group_posts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL REFERENCES public.community_groups(id) ON DELETE CASCADE,
  author_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  body text NOT NULL CHECK (char_length(trim(body)) BETWEEN 1 AND 1500),
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.community_groups ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.community_group_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.community_group_posts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "community_groups_select_all" ON public.community_groups;
CREATE POLICY "community_groups_select_all" ON public.community_groups FOR SELECT USING (true);

DROP POLICY IF EXISTS "community_groups_insert_auth" ON public.community_groups;
CREATE POLICY "community_groups_insert_auth" ON public.community_groups
  FOR INSERT WITH CHECK (auth.uid() = admin_id);

DROP POLICY IF EXISTS "cgm_select_self_or_admin" ON public.community_group_members;
CREATE POLICY "cgm_select_self_or_admin" ON public.community_group_members
  FOR SELECT USING (
    auth.uid() = user_id
    OR EXISTS (SELECT 1 FROM public.community_groups g WHERE g.id = group_id AND g.admin_id = auth.uid())
    OR EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = auth.uid() AND p.role = 'admin')
  );

DROP POLICY IF EXISTS "cgm_insert_pending_self" ON public.community_group_members;
CREATE POLICY "cgm_insert_pending_self" ON public.community_group_members
  FOR INSERT WITH CHECK (auth.uid() = user_id AND status = 'pending');

DROP POLICY IF EXISTS "cgm_update_admin_only" ON public.community_group_members;
CREATE POLICY "cgm_update_admin_only" ON public.community_group_members
  FOR UPDATE USING (
    EXISTS (SELECT 1 FROM public.community_groups g WHERE g.id = group_id AND g.admin_id = auth.uid())
    OR EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = auth.uid() AND p.role = 'admin')
  );

DROP POLICY IF EXISTS "cgp_select_approved_only" ON public.community_group_posts;
CREATE POLICY "cgp_select_approved_only" ON public.community_group_posts
  FOR SELECT USING (
    EXISTS (
      SELECT 1 FROM public.community_group_members m
      WHERE m.group_id = community_group_posts.group_id AND m.user_id = auth.uid() AND m.status = 'approved'
    )
    OR EXISTS (SELECT 1 FROM public.community_groups g WHERE g.id = group_id AND g.admin_id = auth.uid())
    OR EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = auth.uid() AND p.role = 'admin')
  );

DROP POLICY IF EXISTS "cgp_insert_approved_only" ON public.community_group_posts;
CREATE POLICY "cgp_insert_approved_only" ON public.community_group_posts
  FOR INSERT WITH CHECK (
    auth.uid() = author_id
    AND (
      EXISTS (
        SELECT 1 FROM public.community_group_members m
        WHERE m.group_id = community_group_posts.group_id AND m.user_id = auth.uid() AND m.status = 'approved'
      )
      OR EXISTS (SELECT 1 FROM public.community_groups g WHERE g.id = group_id AND g.admin_id = auth.uid())
    )
  );

-- Mosques, Events & Admin-Approved Charity Drives (NO in-app payments)
CREATE TABLE IF NOT EXISTS public.mosques (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL CHECK (char_length(trim(name)) BETWEEN 2 AND 120),
  city text NOT NULL,
  country text DEFAULT '',
  address text DEFAULT '',
  about text DEFAULT '',
  created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  is_verified boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.mosque_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  mosque_id uuid NOT NULL REFERENCES public.mosques(id) ON DELETE CASCADE,
  title text NOT NULL,
  event_date timestamptz NOT NULL,
  description text DEFAULT '',
  created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.mosque_charity_drives (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  mosque_id uuid NOT NULL REFERENCES public.mosques(id) ON DELETE CASCADE,
  title text NOT NULL,
  description text NOT NULL,
  organizer_contact text DEFAULT '',
  external_info_url text DEFAULT '',
  is_approved boolean NOT NULL DEFAULT false,
  created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.mosques ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.mosque_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.mosque_charity_drives ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "mosques_select_all" ON public.mosques;
CREATE POLICY "mosques_select_all" ON public.mosques FOR SELECT USING (true);

DROP POLICY IF EXISTS "mosques_insert_auth" ON public.mosques;
CREATE POLICY "mosques_insert_auth" ON public.mosques FOR INSERT WITH CHECK (auth.uid() = created_by);

DROP POLICY IF EXISTS "mosque_events_select_all" ON public.mosque_events;
CREATE POLICY "mosque_events_select_all" ON public.mosque_events FOR SELECT USING (true);

DROP POLICY IF EXISTS "mosque_events_insert_auth" ON public.mosque_events;
CREATE POLICY "mosque_events_insert_auth" ON public.mosque_events FOR INSERT WITH CHECK (auth.uid() = created_by);

-- Charity drives: public sees ONLY admin-approved drives
DROP POLICY IF EXISTS "charity_select_approved_or_admin" ON public.mosque_charity_drives;
CREATE POLICY "charity_select_approved_or_admin" ON public.mosque_charity_drives
  FOR SELECT USING (
    is_approved = true
    OR auth.uid() = created_by
    OR EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = auth.uid() AND p.role = 'admin')
  );

DROP POLICY IF EXISTS "charity_insert_unapproved_only" ON public.mosque_charity_drives;
CREATE POLICY "charity_insert_unapproved_only" ON public.mosque_charity_drives
  FOR INSERT WITH CHECK (auth.uid() = created_by AND is_approved = false);

DROP POLICY IF EXISTS "charity_update_admin_only" ON public.mosque_charity_drives;
CREATE POLICY "charity_update_admin_only" ON public.mosque_charity_drives
  FOR UPDATE USING (
    EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = auth.uid() AND p.role = 'admin')
  );
