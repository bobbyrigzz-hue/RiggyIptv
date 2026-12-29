# Making future updates

## The release loop

1. Change the code (yourself, or ask Claude with the latest source zip attached, or connect GitHub so
   Claude can push changes directly).
2. For a public release, raise `appVersionName` in `app/build.gradle.kts` (for example `1.0.1`).
   The build number (`versionCode`) rises automatically with every GitHub Actions run, so every build
   installs as an update.
3. Upload the new `RiggyIPTV-source.zip` (same file name) to the repository, or push the change.
4. Wait for the green tick in **Actions**. The new APK is published to **Releases** and the fixed
   link `…/releases/latest/download/RiggyIPTV.apk` now gives the new version.
5. On each Fire TV with 2.5.0 or newer: the app says within a day that there's a new version.
   Settings → **Update now** → **Install**. The first time, Android asks to allow RiggyIPTV to install
   apps. Older versions: Downloader → same link → **Install** → **Install update**. Saved playlists stay
   either way.

## For an app store

App stores bring updates themselves and don't want an app to install anything. Build the version for
them with `./gradlew assembleStore`: the same app without "Update now" and without the permission
`REQUEST_INSTALL_PACKAGES`.

## Rules that keep updates working

- **Always sign with the same keystore.** Don't change or delete the `RIGGY_KEYSTORE_B64` /
  `RIGGY_KEYSTORE_PASSWORD` secrets. Keep a private backup of the keystore file and password
  (for example in a password manager). A different key forces every user to uninstall first,
  which deletes their saved playlists.
- **Never change the package name** `com.riggyiptv.app`. Android would treat it as a different app.
- **Never lower `versionCode`.** Android refuses to downgrade.
- Debug builds install as a separate app (`com.riggyiptv.app.debug`, shown as "RiggyIPTV Debug"),
  so they never overwrite the release version.

## Where to change common things

| Change | File |
|---|---|
| Colours | `app/src/main/java/com/riggyiptv/app/ui/Components.kt` (`object Riggy`) |
| Home screen | `ui/HomeScreen.kt` |
| Menu items | `ui/AppShell.kt` (`railSections`, `sectionIcon`) |
| Player buffering, retries | `player/Playback.kt` (`DefaultLoadControl`, `MAX_RETRIES`) |
| Guide window and limits | `core/Epg.kt` (`XmltvParser` parameters) |
| VPN apps listed | `data/Vpn.kt` (`VpnApps.known`) and `<queries>` in `AndroidManifest.xml` |
| App icon / TV banner | `res/mipmap-*/ic_launcher.png`, `res/drawable-xhdpi/tv_banner.png` (320×180) |
| Dependency versions | `app/build.gradle.kts`, root `build.gradle.kts` |

Run the unit tests after changing anything under `core/`; the cloud build does this automatically.
