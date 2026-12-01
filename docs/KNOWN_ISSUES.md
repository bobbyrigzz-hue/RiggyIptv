# Known issues and unfinished features (1.0.0)

## Must be confirmed before calling it a public release

- **Not yet compiled with the real Android toolchain.** The first GitHub Actions build is the first
  real compile (see TESTING_REPORT.md). Fix any build errors it reports before distributing.
- **Not tested on any physical device or emulator.** Remote navigation, playback and memory use on
  Fire TV Sticks must be checked by hand using the QA plan in TESTING_REPORT.md.

## Limitations by design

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

## Not implemented in 1.0.0

- Catch-up / timeshift TV and recording.
- Programme reminders.
- Audio-track and subtitle selection in the player (the default tracks play).
- Parental controls / PIN lock.
- Catalogue caching between app launches. Live channels reload from the provider each time the app
  starts; movies and series load the first time those sections are opened.
- Reordering playlists or channels, and hiding categories.
- External players (VLC/MX Player hand-off).
- In-app update check. Updates are installed by downloading the same link again in Downloader.
- Multiple guide sources per playlist (one XMLTV address per playlist).
- Translations (English only).

## Things to watch during device testing

- **Very large catalogues** (100,000+ VOD items) on 1 GB TV sticks. Catalogues are streamed rather than
  loaded whole, and the manifest requests a large heap, but memory use hasn't been measured on a device.
- **Very large XMLTV guides**: only channels in the playlist and programmes from 3 hours ago to 36
  hours ahead are kept, with a cap of 120,000 programmes. Parsing time on a Fire TV Stick is unmeasured.
- **Text input on Fire TV**: Compose text fields should open the Fire TV keyboard with OK and let the
  D-pad move away. Confirm this on the device.
- **M3U file import on Fire TV**: many Fire TV models have no system file picker. The app falls back to
  any installed file manager and otherwise explains that the playlist link should be used instead.
- **Channel-number display** uses the provider's `num` field for Xtream and list order for M3U.
- **Release build shrinking (R8)** is on. If the signed release crashes but the debug build works,
  report it; the fix is a keep rule in `app/proguard-rules.pro`.
