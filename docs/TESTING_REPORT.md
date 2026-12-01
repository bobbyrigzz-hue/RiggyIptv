# RiggyIPTV 1.0.0: testing report

Date: 1 December 2026. This report says exactly what was and wasn't tested.

## Summary

| Check | Result |
|---|---|
| Unit tests (`app/src/test`, 39 tests, JUnit 4) | **39 / 39 pass**, locally and in GitHub Actions |
| Integration test: repository against a local fake Xtream/M3U/XMLTV server (31 checks) | **31 / 31 pass** |
| Type-check of core + data layer + view model against Android API stand-ins | **0 errors** |
| Compile of the whole app (all screens, player) against Compose/Media3 stand-ins | **0 errors** |
| Real Gradle/Android build (`assembleDebug`, `assembleRelease`) | **Passes** in GitHub Actions; signed release published |
| On a physical Fire TV / Android TV / phone | Installed and used on a Fire TV by the owner (live TV, series episode, home screen). Full QA plan below still to do |
| On an emulator | **Not tested.** No Android SDK in the build environment |

## Why the APK wasn't compiled here

The environment used to write this version had no access to Google's Maven repository or the
Android SDK (network policy), so Gradle couldn't download the Android Gradle Plugin, Jetpack Compose
or Media3. The project is set up so that GitHub Actions does the real build. **The first cloud build
is the first true compile of the Android code.** The stand-in compile below makes compile errors
much less likely, but it can't prove the real Compose/Media3 signatures match, so the first build
could still fail. If it does, the error lines identify the problem directly.

## What the automated tests cover

**JSON reader**: nested values; numbers sent as strings; escapes and Unicode; round-trip writing;
streaming a top-level array item by item; non-array replies; empty/HTML/truncated input; 5,000-item
arrays across buffer boundaries.

**M3U parser**: BOM; `url-tvg` header; attributes with commas inside quotes; titles containing
commas; `#EXTGRP`; `#EXTVLCOPT` user-agent/referrer; `|User-Agent=` pipe headers; entries without
`#EXTINF`; live/movie/series classification; series grouping into seasons/episodes from
"Name S01E02" titles; stable IDs.

**Xtream Codes**: server address cleanup; `get.php` link detection with URL-encoded passwords;
URL encoding of credentials in API and stream URLs; login states (active, wrong password, expired by
status, expired by date, banned, non-Xtream reply); live format choice from
`allowed_output_formats`; categories (including missing ones); live/movie/series items;
`get_series_info` in all three layouts panels use (object of seasons, nested arrays, flat list);
durations; season names; "Specials".

**XMLTV/EPG**: time parsing with and without offsets/seconds; channel-name normalisation
("UK: BBC One FHD" → "bbcone"); filtering to wanted channels and a time window; gzip guides;
damaged guides (keeps what was read and reports a warning); non-XMLTV input; now/next lookup
including before the first programme; matching by id (case-insensitive) and by display name.

**Safety and storage**: redaction of usernames/passwords from query strings, stream paths and
`user:pass@` URLs; friendly error messages never contain secrets; save/load of playlists, history,
favourites and settings; history de-duplication and 60-item cap; favourite toggling;
accent-insensitive search; resume rules (not under 30 s, not over 95%).

**Integration (real `Repository` + `Http` code over HTTP)**: Xtream login and address normalisation;
wrong password; HTML (non-Xtream) server; HTTP 403; unknown host; **20,000-channel live list streamed
with gzip in ~0.2 s**; category mapping; automatic m3u8 choice from account formats; forced TS;
movies, movie details, series, seasons and episode URLs; gzip XMLTV guide with id and name matching,
filtering and now/next; M3U through an HTTP redirect; advertised guide URL; empty playlist message;
HTTP 404 message; guide URL redaction.

## What needs testing on real devices (manual QA plan)

Run through this on at least one Fire TV Stick (Fire OS 7 or 8), one Android TV/Google TV device and
one phone, with two or three different authorised providers:

1. **Install**: install with Downloader; app tile and banner appear; it opens on the Home screen with focus visible.
2. **Remote navigation**: reach every menu item and button with the D-pad only; the white focus ring
   is always visible; Back returns to the previous screen and restores focus; Back on Home exits.
3. **Add playlists**: Xtream (correct, wrong password, expired account, server without `http://`),
   M3U link, Xtream `get.php` link (should become Xtream), M3U file (on Fire TV this needs a file manager app).
4. **Live TV**: categories; play; ▲/▼ and CH+/− zapping, including fast repeated presses; Menu key favourites;
   now/next shown when the guide matches.
5. **Playback robustness**: unplug the network during playback (expect retries, then an error with
   Try again); a dead channel (clear error); switch apps and come back (playback pauses and resumes); HLS vs TS setting.
6. **Movies and series**: detail pages; resume; Play from start; seasons; episode playback; next episode
   starts automatically; progress bars in Recently Watched.
7. **TV guide**: large provider guides (memory use and loading time on a 1 GB Fire TV Stick); Earlier/Now/Later;
   OK on a current programme plays the channel.
8. **VPN**: status with no VPN, with WireGuard/OpenVPN connected, and with split tunnelling excluding RiggyIPTV;
   Open/Get buttons; Android VPN settings button (may open main settings on Fire TV).
9. **Phone/tablet**: touch works; narrow screens use the compact icon menu; rotation keeps playback.
10. **Security**: no passwords appear in any on-screen error; "Remove all data" clears everything.

## How to run the tests yourself

Cloud: every GitHub Actions run executes `testDebugUnitTest`; the HTML report is included in the
`RiggyIPTV-apks` download (`test-report/`). Locally with JDK 17: `./gradlew testDebugUnitTest`.
