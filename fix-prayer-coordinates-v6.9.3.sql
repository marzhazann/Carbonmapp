-- ============================================================================
-- CARBON v6.9.3 — One-time Supabase cleanup for wrong 8.8889 / 7.7778 coords
-- Safe & idempotent. Run in Supabase Dashboard -> SQL Editor if any user rows
-- saved the bogus test coordinates before v6.9.3.
-- ============================================================================

-- 1. Clean public.prayer_settings (if table exists)
DO $$
BEGIN
  IF to_regclass('public.prayer_settings') IS NOT NULL THEN
    UPDATE public.prayer_settings
    SET
      city = 'Colombo',
      country = 'Sri Lanka',
      lat = 6.9271,
      lng = 79.8612,
      method = 99,
      school = 0,
      updated_at = now()
    WHERE (abs(lat - 8.8889) < 0.02 AND abs(lng - 7.7778) < 0.02)
       OR (lower(coalesce(country, '')) LIKE '%sri lanka%' AND (lat < 5.8 OR lat > 9.95 OR lng < 79.4 OR lng > 82.05))
       OR (lower(coalesce(city, '')) LIKE '%colombo%' AND (lat < 5.8 OR lat > 9.95 OR lng < 79.4 OR lng > 82.05));
  END IF;
END $$;

-- 2. Clean public.user_settings.prayer_settings JSONB (if table exists)
DO $$
BEGIN
  IF to_regclass('public.user_settings') IS NOT NULL THEN
    UPDATE public.user_settings
    SET
      prayer_settings = coalesce(prayer_settings, '{}'::jsonb) || jsonb_build_object(
        'location', jsonb_build_object(
          'city', 'Colombo',
          'country', 'Sri Lanka',
          'lat', 6.9271,
          'lng', 79.8612,
          'timeZone', 'Asia/Colombo',
          'source', 'default'
        ),
        'city', 'Colombo',
        'country', 'Sri Lanka',
        'lat', 6.9271,
        'lng', 79.8612,
        'timeZone', 'Asia/Colombo',
        'method', 99,
        'school', 0
      ),
      updated_at = now()
    WHERE prayer_settings IS NOT NULL
      AND (
        (
          abs(coalesce(nullif(prayer_settings->>'lat', '')::double precision, 0) - 8.8889) < 0.02
          AND abs(coalesce(nullif(prayer_settings->>'lng', '')::double precision, 0) - 7.7778) < 0.02
        )
        OR (
          (lower(coalesce(prayer_settings->>'country', '')) LIKE '%sri lanka%'
           OR lower(coalesce(prayer_settings->>'city', '')) LIKE '%colombo%')
          AND (
            coalesce(nullif(prayer_settings->>'lat', '')::double precision, 0) < 5.8
            OR coalesce(nullif(prayer_settings->>'lat', '')::double precision, 0) > 9.95
            OR coalesce(nullif(prayer_settings->>'lng', '')::double precision, 0) < 79.4
            OR coalesce(nullif(prayer_settings->>'lng', '')::double precision, 0) > 82.05
          )
        )
      );
  END IF;
END $$;
