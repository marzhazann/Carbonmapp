# CARBON (v7.0.0)

Ready-to-upload GitHub Pages package for **CARBON v7.0.0**.
Supabase is pre-configured automatically — users do not need to enter any URL or key in Settings.

## Setup / Upgrade
1. Open **Supabase Dashboard → SQL Editor**, paste `carbon-v7.0.0-security-and-rls.sql`, and click **Run**. (Safe and idempotent — will not delete existing user data.)
2. Upload all files in this folder (including `index.html`, `version.json`, and `sw.js`) to your GitHub repository root (`main` branch).
3. In **Settings → Pages**, deploy from `main` / `/ (root)`.
4. Ensure your GitHub Pages URL is listed in **Supabase → Authentication → URL Configuration**.

## What Changed in v7.0.0
- **Prayer Times & Lock:** Selectable calculation method and Asr school (Shafi'i / Hanafi) now work for Sri Lanka users instead of being reset; fixed `adhan.PrayerTimes` date handling and timezone helpers; persisted active lock `endMs` in `localStorage` so refreshing cannot skip it; redesigned lock popup with white background (`#FFFFFF`), black text (`#161616`), and rotating animated countdown.
- **Design System:** Light mode (`#FFFFFF` bg/cards, `#D3C3B9` border, `#161616` text), Dark mode (`#161616` bg, `#10232A` cards, `#FFFFFF` text), `#B58863` buttons/highlights with `#161616` text, rounded cards, smooth animations, and `Inter` as the primary UI font.
- **Safety & Speed:** Optimistic rollbacks on failed Like/Save actions, defense-in-depth `user_id` ownership checks on post/comment edit & delete, complete RLS SQL migration (`public.posts`, `public.likes`, `public.comments`, `public.blocks`, `public.content_reports`, `public.saved_posts`, `public.profiles_public`), and gradual feed pagination (`Load more posts`).
