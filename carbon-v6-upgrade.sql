-- ============================================================================
-- CARBON Islamic Upgrade (v6.0.0) — New Tables & RLS (Steps 4, 5 & 6)
-- Run in Supabase Dashboard -> SQL Editor AFTER carbon-islamic-upgrade.sql
-- Safe & idempotent (re-runnable). ZERO Supabase Storage buckets created.
-- ============================================================================

-- 1. STEP 4: PRIVATE QURAN NOTES (per user, per ayah)
CREATE TABLE IF NOT EXISTS public.quran_notes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  surah_number integer NOT NULL CHECK (surah_number BETWEEN 1 AND 114),
  ayah_number integer NOT NULL CHECK (ayah_number >= 1),
  note text NOT NULL CHECK (char_length(trim(note)) BETWEEN 1 AND 2000),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, surah_number, ayah_number)
);

ALTER TABLE public.quran_notes ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "quran_notes_select_own" ON public.quran_notes;
CREATE POLICY "quran_notes_select_own" ON public.quran_notes
  FOR SELECT USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "quran_notes_insert_own" ON public.quran_notes;
CREATE POLICY "quran_notes_insert_own" ON public.quran_notes
  FOR INSERT WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "quran_notes_update_own" ON public.quran_notes;
CREATE POLICY "quran_notes_update_own" ON public.quran_notes
  FOR UPDATE USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "quran_notes_delete_own" ON public.quran_notes;
CREATE POLICY "quran_notes_delete_own" ON public.quran_notes
  FOR DELETE USING (auth.uid() = user_id);

-- 2. STEP 5: PRIVATE SALAH TRACKER (strictly owner-only)
CREATE TABLE IF NOT EXISTS public.salah_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  log_date date NOT NULL DEFAULT CURRENT_DATE,
  fajr boolean NOT NULL DEFAULT false,
  dhuhr boolean NOT NULL DEFAULT false,
  asr boolean NOT NULL DEFAULT false,
  maghrib boolean NOT NULL DEFAULT false,
  isha boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, log_date)
);

ALTER TABLE public.salah_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "salah_logs_select_own" ON public.salah_logs;
CREATE POLICY "salah_logs_select_own" ON public.salah_logs
  FOR SELECT USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "salah_logs_insert_own" ON public.salah_logs;
CREATE POLICY "salah_logs_insert_own" ON public.salah_logs
  FOR INSERT WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "salah_logs_update_own" ON public.salah_logs;
CREATE POLICY "salah_logs_update_own" ON public.salah_logs
  FOR UPDATE USING (auth.uid() = user_id);

-- 3. STEP 6: PRIVATE RAMADAN FASTING, TARAWEEH & 30-DAY QURAN PLAN
CREATE TABLE IF NOT EXISTS public.ramadan_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  ramadan_year integer NOT NULL,
  day_number integer NOT NULL CHECK (day_number BETWEEN 1 AND 30),
  fasted boolean NOT NULL DEFAULT false,
  taraweeh boolean NOT NULL DEFAULT false,
  juz_done boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, ramadan_year, day_number)
);

ALTER TABLE public.ramadan_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "ramadan_logs_select_own" ON public.ramadan_logs;
CREATE POLICY "ramadan_logs_select_own" ON public.ramadan_logs
  FOR SELECT USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "ramadan_logs_insert_own" ON public.ramadan_logs;
CREATE POLICY "ramadan_logs_insert_own" ON public.ramadan_logs
  FOR INSERT WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "ramadan_logs_update_own" ON public.ramadan_logs;
CREATE POLICY "ramadan_logs_update_own" ON public.ramadan_logs
  FOR UPDATE USING (auth.uid() = user_id);
