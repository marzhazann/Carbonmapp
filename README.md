# CARBON

Ready-to-upload GitHub Pages package for **CARBON** (v4.8.1).
Supabase is pre-configured automatically — users do not need to enter any URL or key in Settings.

## Setup (one time)
1. Open **Supabase Dashboard → SQL Editor**, paste `supabase-setup.sql`, and click **Run**.
2. Upload all files in this folder (including `version.json` and `sw.js`) to your GitHub repository root (`main` branch).
3. Go to **Settings → Pages** → **Deploy from a branch** → `main` / `/ (root)` → **Save**.
4. Add your GitHub Pages URL (`https://<your-username>.github.io/<repo>/`) in **Supabase → Authentication → URL Configuration**.

## How to push a new update to everyone
1. Bump `"version"` in `version.json` (and update `CARBON_APP_VERSION` in `index.html` and `CACHE_NAME` in `sw.js` to match).
2. Upload the updated files to GitHub.
3. Everyone using the app will automatically see the **Update available** banner and can update in one click without losing messages or profile data.
