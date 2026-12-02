# RiggyIPTV for LG TVs (webOS)

A packaged web app for webOS TV 4.0 and newer (LG TVs from 2018 on). It shares the "Add from phone"
page and playlist formats with the Android and Apple apps. Version **1.0.0**, app id `com.riggyiptv.app`.

## In this version

- Xtream Codes logins and M3U/M3U8 links, several saved playlists, typed with the remote or sent from a phone
- Live TV with categories, favourites and now/next; channel up/down in the player
- Movies and series with resume, next episode and "Continue"
- Favourites, Recently Watched, search, settings
- Works with the arrow keys and OK, and with the Magic Remote pointer and wheel

## Not in this version yet

- The TV Guide grid and catch-up
- Opening an M3U file from storage (use a link, or send it from a phone)
- `User-Agent` / `Referer` headers inside M3U files (a TV web app can't set them)
- The VPN screen

## Get the install file

Direct download, which also works from a phone:
<https://github.com/bobbyrigzz-hue/RiggyIptv/releases/download/webos-test/com.riggyiptv.app_1.0.0_all.ipk>

The store artwork is on the same page:
<https://github.com/bobbyrigzz-hue/RiggyIptv/releases/tag/webos-test>. Each LG build replaces these files.

## Try it on a real LG TV (do this before submitting)

This needs an LG TV and a computer on the same network.
LG's guide: <https://webostv.developer.lge.com/develop/getting-started/developer-mode-app>

1. Make a free account at <https://webostv.developer.lge.com>.
2. On the TV, install **Developer Mode** from the LG Content Store, sign in, turn Dev Mode on (the TV
   restarts), then turn **Key Server** on.
3. On the computer: `npm install -g @webos-tools/cli`
4. `ares-setup-device` (add the TV, named `tv`, with the IP address shown in Developer Mode; port 9922, user `prisoner`)
5. `ares-novacom --device tv --getkey` (type the passphrase shown on the TV)
6. `ares-install --device tv com.riggyiptv.app_1.0.0_all.ipk`
7. `ares-launch --device tv com.riggyiptv.app`

### What only a real TV can confirm

The automated tests run in desktop Chrome against a fake provider. These still need a TV:

- [ ] Playlists load from a real provider (webOS may block some servers' replies with its cross-origin rules)
- [ ] Live channels play, both HLS and MPEG-TS (Settings → Live stream format)
- [ ] Movies and episodes play and resume; unsupported formats show a clear message
- [ ] Back on the Home screen shows the TV's exit prompt (webOS 6+) or the TV's Home screen (older)
- [ ] Magic Remote pointer and wheel; the on-screen keyboard in every text field
- [ ] The QR code scans from the sofa and a playlist sent from the phone arrives
- [ ] Switching channels quickly with a provider that allows one connection
- [ ] Leaving the app (Home button) stops the stream, and coming back restarts it

A forum user reported live IPTV streams freezing after a second or two on a webOS 26 TV, in several
apps ([thread](https://forum.webostv.developer.lge.com/t/bug-report-live-iptv-streams-freeze-after-1-2-seconds-on-webos-26/28360)).
It isn't confirmed by LG, but include a 2026 TV in testing if you can.

## Submit to LG

1. **Seller account** at <https://seller.lgappstv.com> (individual or company). In late November 2026 a
   developer outside Korea [reported](https://forum.webostv.developer.lge.com/t/seller-lounge-sign-up-returns-404-other-countries-except-korea/28598)
   the sign-up buttons giving a 404 page; LG's reply pointed to `sellerlounge@lge.com`.
2. **Files:** the `.ipk`, `store-icon-400.png`, `launcher-background-1920x1080.jpg` and screenshots.
   Four 1920×1080 screenshots (`screenshot-*.jpg`, captured from the app in desktop Chrome with the test
   playlist) are on the release page. LG [recommends](https://webostv.developer.lge.com/develop/specifications/app-resolution)
   a second 1280×720 package for Full HD TVs; this version only builds the 1920×1080 one.
3. **UX scenario:** use the template in Seller Lounge; the text below fills it.
4. **Self checklist:** download the current form from
   <https://webostv.developer.lge.com/distribute/app-self-checklist> and fill it with what you saw on a
   real TV. LG rejects old forms and incomplete ones.
5. **Test playlist for LG's testers:** the app ships with no content, so give LG this M3U link
   (two live test streams from Mux and Apple, plus two test movies and a two-episode test series made for
   this app and served from this repository through jsDelivr):
   <https://raw.githubusercontent.com/bobbyrigzz-hue/RiggyIptv/lg-webos/webos/demo/test.m3u>.
   Check every entry on a TV first (the outside trailer files used before did not play on a real LG TV).
   The link points at the `lg-webos` branch; update it here and in LG's form if the branch goes away.
6. **Privacy policy:** link to [PRIVACY.md](../PRIVACY.md) on GitHub.

### Store text

- **Title:** RiggyIPTV
- **Short description:** Play your own IPTV playlists on your LG TV.
- **Description:** RiggyIPTV is a media player for playlists you already have. Add an Xtream Codes
  login or an M3U link with the remote, or send it from your phone with a QR code. Browse live TV,
  movies and series, keep favourites and continue where you stopped. RiggyIPTV doesn't provide, sell
  or link to any channels, playlists or videos. Use only playlists you're authorised to access.

### UX scenario text

| Step | Action | Expected result |
|---|---|---|
| 1 | Launch the app | Home screen. With no playlist, "Add your first playlist" is selected |
| 2 | OK on that button | Add playlist screen: Xtream Codes / M3U link, text fields, and a QR code for adding from a phone |
| 3 | Select a field, press OK | The TV keyboard opens; Enter or Back closes it |
| 4 | Enter the test login, choose "Add playlist" | The login is checked, then Home returns with Live TV selected |
| 5 | Open Live TV | Categories on the left, channels in the middle, now/next on the right |
| 6 | OK on a channel | Full-screen playback. CH+ / CH- change channel; Back hides the controls, Back again closes |
| 7 | Yellow button or ☆ on a channel | Channel is added to or removed from Favourites |
| 8 | Open Movies, choose a poster, Play | Playback with seek buttons; on return, "Resume from …" is offered |
| 9 | Open Series, choose a show and episode | The next episode starts when one ends; "Continue S… E…" is offered later |
| 10 | Open Search, type a name, Search | Matching channels, movies and series |
| 11 | Playlists → Delete | A confirmation, then the playlist and its history are removed |
| 12 | Settings → Remove all data | A confirmation, then all saved data is removed |
| 13 | Back from any section | Returns to the previous screen |
| 14 | Back on Home | The TV's exit prompt or Home screen |

## For developers

```
webos/app/          the app (plain HTML, CSS and ES2016 scripts; no libraries)
webos/test/         unit tests: node --test webos/test/*.test.js
webos/test/browser/ remote-control test in headless Chrome (needs ffmpeg and Python playwright)
webos/tools/        check-compat.js: fails on features webOS TV 4.x lacks (needs acorn)
webos/store/        store artwork
```

webOS TV 4.x runs Chromium 53, so: no `async`/`await`, no object spread, no CSS grid or flex `gap`,
and no module scripts. Package locally with `ares-package webos/app --outdir dist --no-minify`.
