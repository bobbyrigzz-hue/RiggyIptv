# RiggyIPTV

A free IPTV player for Amazon Fire TV, Android TV, Google TV and Android phones/tablets.
Users install the app and add **their own, legally authorised** playlists. There are no RiggyIPTV
accounts, no subscriptions, no ads, no analytics, and no bundled channels or content.

Version **2.8.0** (Android package `com.riggyiptv.app`, minimum Android 6.0 / API 23, target API 35).

## What's in the app

| Area | What works |
|---|---|
| Playlists | Xtream Codes login; M3U/M3U8 link; local M3U file; several saved playlists; refresh, edit, delete; Xtream `get.php` links are added as Xtream automatically; account expiry shown; plain-HTTP playlists are flagged |
| Add from phone | Each TV has a unique code (RIG-XXXX-XXXX) and QR code on the Add Playlist screen. Scanning it opens a web page (GitHub Pages, `docs/add/`) where anyone with the link can send a playlist, also by pasting a provider's whole message; it's encrypted on the phone for that TV only (ECDH P-256 + AES-256-GCM) and passed through the public ntfy.sh relay. The TV checks on start-up, when it returns to the front and every 10 s on the Add Playlist screen. A new link can be made in Settings |
| Live TV | Categories; channel list with logos, numbers and now/next programme; favourite toggle (heart button or the remote's Menu key) |
| Movies | Categories; poster grid with a search box; a page for each film with its wide picture, plot, cast, length and rating, Play / Resume / From the start, and more like it |
| Series | Categories; poster grid with a search box; series page with its wide picture, seasons, episode list, per-episode progress; "Continue S2 E3"; auto-play next episode; the next episode, and new ones as they come out, under Continue watching on the home |
| Catch-up | Xtream Codes channels with archive (⟲ button on the channel, "Catch up" and "From start" in the player); day-by-day list of recorded programmes; past programmes in the TV Guide play directly; M3U catch-up (`catchup` / `catchup-days` / `catchup-source`, shift, append, default, flussonic, xc) using guide data |
| Home (Classic box) | The sections along the bottom and the chosen one's categories in a list above it, gathered by country; clock, date and the weather (MET Norway, through `relay/`); numbers typed on the remote go straight to a channel. "Modern", with the menu down the side, is in Settings |
| TV Guide | XMLTV (plain or .gz) from the provider, the M3U header or a custom address; channel matching by id and by normalised name; 3-hour grid with Earlier/Now/Later; programme details; the whole guide can be moved by half hours when a provider's times are wrong |
| Player | Media3/ExoPlayer; HLS, MPEG-TS, MP4/MKV and other progressive formats; automatic retry (3 attempts), automatic HLS↔TS fallback, live-window recovery; buffering and error screens; resume position for movies/episodes; channel up/down and the last channel; picture size; sleep timer; the TV can change to the speed of the channel ("Smoother motion"); loud and quiet channels made equally loud ("Even volume", ITU-R BS.1770); lip sync, for one channel or for everything; playback speed; the next episode told of before it begins; details of the stream; opening with the last channel; the same channel in 4K, Full HD or HD with one button, offered by itself when one keeps stopping or the TV can't show it (films too); the language of the sound is remembered, subtitles stay on within a series; subtitles in four sizes, outlined or on a dark box |
| Library | Favourites, with the channels in your own order; Recently Watched with progress; search across channels, movies, series and what's on TV in the next two days; only the countries you watch, for playlists from all over the world; countries and categories can be hidden, with a PIN if wanted |
| VPN | Honest VPN status (from Android); detects split-tunnelling; open/install WireGuard and OpenVPN Connect (and other common VPN apps if installed); setup and config-import instructions |
| TV remote | Every screen works with D-pad, OK, Back, Menu and media keys; visible white focus ring; focus is restored after Back or closing the player; a safety net re-focuses the menu if focus is ever lost |
| Settings | A menu down the side with what belongs to each line beside it; Connection check, which says in plain words whether it's the Wi-Fi, the internet, the provider or the subscription when something stops |
| Updates | When the app was installed from a file: it looks once a day for a newer version, and "Update now" downloads it, checks it and hands it to Android's installer. The build for app stores (`./gradlew assembleStore`) has none of this, nor the permission for it |
| Security | Playlists, logins, favourites and history encrypted with AES-256-GCM using a key in the Android Keystore; excluded from backups; passwords redacted from every error message; no logging of URLs |

## Project layout

```
app/src/main/java/com/riggyiptv/app/
  core/      Pure Kotlin, no Android: JSON streaming reader, M3U parser, Xtream API, XMLTV parser,
             EPG matching, error messages, redaction, storage codecs. Fully unit-tested.
  data/      Android: HTTP client, Keystore-encrypted storage, repository, VPN detection.
  player/    Playback controller (ExoPlayer, retries, fallbacks) and the full-screen player UI.
  ui/        Jetpack Compose TV interface: theme, focus system, every screen, view model.
app/src/test/  JUnit tests for core/ (39 tests).
.github/workflows/build-apk.yml   Cloud build (see below).
docs/      Install guide, testing report, known issues, update guide, release checklist.
```

## Building in the cloud (no computer needed)

The GitHub Actions workflow in `.github/workflows/build-apk.yml` runs the unit tests, builds a debug
APK and (once signing secrets are added) a signed release APK, then publishes a GitHub Release.
The newest APK is always at:

```
https://github.com/<your-user>/<your-repo>/releases/latest/download/RiggyIPTV.apk
```

Full step-by-step instructions for doing this from an iPhone and installing on a Fire TV Stick:
**[docs/INSTALL_IPHONE_AND_FIRE_TV.md](docs/INSTALL_IPHONE_AND_FIRE_TV.md)**.

### Signing secrets

Android only installs an update over an existing app if both are signed with the same key. Add two
repository secrets (GitHub → Settings → Secrets and variables → Actions → New repository secret):

| Secret | Value |
|---|---|
| `RIGGY_KEYSTORE_B64` | the keystore file encoded as base64 (one long line of text) |
| `RIGGY_KEYSTORE_PASSWORD` | the keystore password |

The key alias is `riggyiptv`. Keep the keystore and password backed up somewhere private: if they're
lost, existing users must uninstall RiggyIPTV (losing their saved playlists) to install future versions.
Never commit the keystore to the repository; `.gitignore` already excludes it.

## Building on a computer (optional)

Open the folder in Android Studio (Ladybug or newer), let Gradle sync, then
**Build → Build App Bundle(s) / APK(s) → Build APK(s)**. Or from a terminal with JDK 17:

```
./gradlew testDebugUnitTest assembleDebug
```

For a signed release locally, create `keystore.properties` in the project root (it's git-ignored):

```
storeFile=/path/to/riggyiptv-release.jks
storePassword=...
keyAlias=riggyiptv
keyPassword=...
```

then run `./gradlew assembleRelease`.

## Versions

Android Gradle Plugin 8.7.3 · Gradle 8.11.1 · Kotlin 2.0.21 · JDK 17 · compileSdk/targetSdk 35 ·
Compose BOM 2024.12.01 · Media3 1.5.1 · Coil 2.7.0.

## Documentation

- [Install on Fire TV from an iPhone](docs/INSTALL_IPHONE_AND_FIRE_TV.md)
- [Testing report](docs/TESTING_REPORT.md)
- [Known issues and unfinished features](docs/KNOWN_ISSUES.md)
- [Making future updates](docs/UPDATING.md)
- [Release checklist](docs/RELEASE_CHECKLIST.md)
- [Privacy policy](PRIVACY.md)

## Content and legal

RiggyIPTV is a media player only. It doesn't provide, sell, host or link to any channels, playlists
or media. Users are responsible for only adding playlists they are authorised to use.
