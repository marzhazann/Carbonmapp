# Ghiras (v8.1.0)

Ready-to-upload GitHub Pages package for **Ghiras (CARBON) v8.1.0** — Islamic Social Media.

## What's Fixed in v8.1.0
- **Update Loop Fixed:** Synced `CARBON_APP_VERSION`, `sw.js` cache name, and `version.json` to `8.1.0`. Service worker updates verify `version.json` before showing the banner.
- **Smooth Round Floating B&W Tab Bar:** Removed competing `#cv73-nav-pill` and layout-thrashing observer; unified into one crisp frosted black-and-white pill with a smooth flowing wave and centered `48×48` active circle.
- **Gold-and-Black Toggles:** Unified `.switch` and `.desert-toggle` styles.
- **Cloudinary Optimization:** Added automatic `f_auto,q_auto` URL optimization for Cloudinary images and videos (cloud name `gwelyuio`, unsigned preset `Carbon`).
- **On-Screen-Only Video Playback:** Added `IntersectionObserver` for feed videos so off-screen videos pause automatically.
- **Commenter Avatars & Names:** Batched profile hydration fills real commenter & author avatars from `profiles_public` / `profiles`.
- **Double-Tap Guard & Offline Bar:** Prevented duplicate submits on rapid taps and added a non-blocking offline banner with one-tap Retry.
- **Consolidated RLS SQL:** Run `ghiras-v8.1.0-all-fixes-and-rls.sql` in Supabase SQL Editor.
