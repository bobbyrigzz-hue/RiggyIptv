# Build RiggyIPTV from an iPhone and install it on a Fire TV Stick

You need: an iPhone with Safari, a free GitHub account, and a Fire TV device that runs **Fire OS**
(Android-based). No computer is required.

> **Check your Fire TV model first.** The Fire TV Stick 4K Select (2025) and Fire TV Stick HD (2026)
> run Amazon's Vega OS, which isn't Android and can't install Android apps (APK files) at all.
> Fire TV Stick (2nd/3rd gen), Lite, 4K, 4K Max and Fire TV Cube run Fire OS and are supported.
> On the TV: **Settings → My Fire TV → About** shows the model and software.

---

## Part 1: Put the project on GitHub (once)

Tip: GitHub's phone layout hides some buttons. In Safari, tap **aA** in the address bar →
**Request Desktop Website** when a button below is missing.

1. Go to **github.com** and sign in (or create a free account).
2. Tap **+** (top right) → **New repository**.
   - Name: `riggyiptv`
   - Visibility: **Public**. Downloader on the Fire TV can only fetch files from a public link.
     (The source code becomes visible; your signing key and passwords never go in the repository.)
   - Tick **Add a README file**.
   - Tap **Create repository**.
3. Add the two signing secrets **before** the first build, so every build can update the previous one:
   - In the repository: **Settings → Secrets and variables → Actions → New repository secret**.
   - Name `RIGGY_KEYSTORE_B64`. Value: open `keystore-base64.txt` in the Files app, select all, copy, paste.
   - Add a second secret named `RIGGY_KEYSTORE_PASSWORD`. Value: the password from `signing-password.txt`.
4. Upload the project: go back to the repository's **Code** tab → **Add file → Upload files** →
   **choose your files** → pick `RiggyIPTV-source.zip` from Files → **Commit changes**.
   Keep the file name exactly `RiggyIPTV-source.zip`.
5. Add the build workflow:
   - **Add file → Create new file**.
   - In the name box type: `.github/workflows/build-apk.yml` (each `/` makes a folder).
   - Open `build-apk.yml` in the Files app, select all, copy, and paste it into the big text box.
   - Tap **Commit changes**.
6. The build starts by itself. Open the **Actions** tab to watch it. It takes about 8–15 minutes.
   - A green tick means it worked. The repository's **Releases** section (right side of the Code tab)
     now has `RiggyIPTV.apk`.
   - A red cross means the build failed. Open the failed run, tap the failed step, and copy the
     red error lines, then send them to Claude. Better: connect GitHub to Claude (claude.ai →
     Settings → Connectors) so Claude can read the logs and push fixes itself.

Your permanent download link (always the newest build):

```
https://github.com/YOUR-GITHUB-NAME/riggyiptv/releases/latest/download/RiggyIPTV.apk
```

Long links are tedious to type on a TV remote. Make a short one at **tinyurl.com** (paste the link
above, choose an alias such as `riggyiptv`), giving `tinyurl.com/riggyiptv`. The short link keeps
working for future versions because it points at "latest".

### Turn on the "Add from phone" page (once)

In the repository: **Settings → Pages**. Under *Build and deployment* choose **Deploy from a branch**,
branch **main**, folder **/docs**, then **Save**. After a minute or two the page is live at
`https://YOUR-GITHUB-NAME.github.io/RiggyIptv/add/`. The QR code on the TV opens it.

---

## Part 2: Install on the Fire TV Stick

1. **Install Downloader.** On the Fire TV home screen choose **Find → Search**, type `Downloader`,
   and install the orange **Downloader** app by AFTVnews.
2. **Show Developer options** (hidden by default):
   **Settings → My Fire TV → About**, highlight your device name (for example "Fire TV Stick 4K")
   and press **OK/Select 7 times** until it says *"You are now a developer"*.
3. Press **Back** once. Choose **Developer options → Install unknown apps → Downloader** and turn it **On**.
   (Older Fire OS shows **Apps from Unknown Sources → On** instead.)
4. Open **Downloader**. Allow access to files if asked. In the address box enter your link
   (for example `tinyurl.com/riggyiptv`) and select **Go**.
5. When the download finishes, select **Install**, then **Open** (or **Done**).
   Downloader then offers to delete the APK file: choose **Delete** to save space; the app stays installed.
6. RiggyIPTV is now under **Your Apps & Channels**. To pin it, highlight it, press the
   **Menu (≡)** button and choose **Move to front**.

### First use

1. Choose **Add Playlist** and enter your provider's Xtream Codes details (server, username, password)
   or an M3U link. Use the on-screen keyboard; press **Next**/**Done** on the keyboard to move on.
2. Live TV opens when the playlist loads. The TV guide loads in the background.
3. Remote controls in the player: **▲/▼** or **CH+/CH−** change channel, **OK** shows the controls,
   **◀/▶** seek in movies and episodes, **Menu (≡)** adds or removes a favourite, and **Back** closes.

---

## Updating to a new version

1. Upload the new `RiggyIPTV-source.zip` to the repository using the same file name. GitHub replaces
   the old file. Then commit; the build runs automatically.
2. On the Fire TV, with RiggyIPTV 2.5.0 or newer: **Settings → Update now → Install**. The app says so
   itself within a day. The first time, the TV asks to allow RiggyIPTV to install apps: choose
   **Settings**, turn RiggyIPTV on and press **Back**.
   With an older version: open Downloader, enter the same link, select **Install**, and confirm
   **Install update**. Playlists, favourites and history are kept either way.

## Troubleshooting

| Problem | What to do |
|---|---|
| "App not installed" when updating | The installed copy was signed with a different key (for example a test build made before the secrets were added). Uninstall RiggyIPTV once, then install again. |
| Downloader isn't in the "Install unknown apps" list | A Fire TV settings bug in August/September 2026 caused this; Amazon released a fix in mid-September 2026. Update the Fire TV (**Settings → My Fire TV → About → Check for updates**). Turning ADB debugging off and on again sometimes refreshes the list. |
| Downloader says 404 / file not found | The repository is private, or no build has finished yet. Check the Actions tab and the repository visibility. |
| No "Developer options" even after pressing 7 times | The device probably runs Vega OS (see the top of this page) and can't install APKs. |
| A channel won't play | Try **Settings → Live stream format → HLS**. The player also switches format automatically once before showing an error. |
