-- ============================================================================
-- CARBON v6.8.0 Prayer Time Lock — Server Time & Backend Guard (Optional)
-- Run in Supabase Dashboard -> SQL Editor. Safe & idempotent (re-runnable).
-- ============================================================================

-- 1. Server-authoritative UTC time RPC so clients cannot bypass the lock
--    by changing their phone/device clock.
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

-- 2. Optional table to persist user's prayer lock preferences server-side
CREATE TABLE IF NOT EXISTS public.prayer_settings (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  city text NOT NULL DEFAULT 'Colombo',
  country text NOT NULL DEFAULT 'Sri Lanka',
  lat double precision NOT NULL DEFAULT 6.9271,
  lng double precision NOT NULL DEFAULT 79.8612,
  method integer NOT NULL DEFAULT 1,
  school integer NOT NULL DEFAULT 0,
  adjustments jsonb NOT NULL DEFAULT '{"Fajr":0,"Dhuhr":0,"Asr":0,"Maghrib":0,"Isha":0}'::jsonb,
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.prayer_settings ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE tablename = 'prayer_settings' AND policyname = 'prayer_settings_own_rw'
  ) THEN
    CREATE POLICY prayer_settings_own_rw
      ON public.prayer_settings
      FOR ALL
      USING (auth.uid() = user_id)
      WITH CHECK (auth.uid() = user_id);
  END IF;
END $$;
