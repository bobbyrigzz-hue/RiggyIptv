# Known issues and limits

Up to date for version 2.5.0.

## Limits by design

- **Fire TV models with Vega OS** (Fire TV Stick 4K Select, Fire TV Stick HD 2026) can't run Android
  apps, so RiggyIPTV can't be installed on them.
- **Android 6.0 (API 23) or newer is required.** Very old Fire TV Sticks on Fire OS 5 (Android 5.1)
  aren't supported, because the Android Keystore encryption needs API 23.
- **VPN**: RiggyIPTV doesn't create, sell or control VPN connections. It reports only what Android
  exposes (whether this app's traffic uses a VPN, or whether a VPN is excluding it). It can't show the
  VPN's server or country. VPN apps are detected by package name; uncommon VPN apps aren't listed
  but still work.
- **Plain HTTP** must be allowed because most IPTV providers don't offer HTTPS. HTTPS is tried first
  when a server address has no `http://`/`https://`, and HTTP playlists are labelled "not encrypted".
- **Reminders** are told while the app is open. A TV doesn't start an app by itself for this.
- **Catch-up** reaches as far back as the provider keeps recordings (Xtream Codes), or as far as the
  TV guide goes (M3U).

## Add from phone

- Uses the free public ntfy.sh relay. Messages wait there for about 12 hours, so open RiggyIPTV on
  the TV within that time. If ntfy.sh is unavailable, adding from a phone doesn't work (adding with
  the remote still does). The relay can be swapped for a self-hosted ntfy server in `PairingRelay`.
- The phone page needs GitHub Pages switched on for the repository (Settings → Pages → main, /docs).

## Update now

- The first time, Android asks to allow RiggyIPTV to install apps (Settings there → turn on
  RiggyIPTV → Back). The update then goes on by itself. Android 11 (Fire OS 8) closes RiggyIPTV at that
  moment: open it again within a quarter of an hour, and it goes on there. On Android 6 and 7 one switch,
  "Unknown sources", is for all apps.
- A TV needs about 60 MB of free space for an update.

## Not in the app

- Recording to the TV.
- External players (VLC/MX Player hand-off).
- Several guide sources per playlist (one XMLTV address per playlist).
- Languages other than English.
- Your own order for categories and playlists (favourite channels can be moved).

## Things that depend on the TV

- **MPEG-2 and some 4K HEVC channels** need a decoder that not every stick has. The app says so when
  a picture can't be shown.
- **M3U file import on Fire TV**: many Fire TV models have no system file picker. The app falls back to
  any installed file manager and otherwise explains that the playlist link should be used instead.
- **Release build shrinking (R8)** is on. If the signed release misbehaves but the debug build works,
  report it; the fix is a keep rule in `app/proguard-rules.pro`.
