# RiggyIPTV privacy policy

RiggyIPTV is a free media player. It has no user accounts, advertising, analytics or tracking.

**What's stored, and where.** The playlists you add (including any provider username and password),
your favourites, watch history, settings and the PIN for hidden categories (saved only as a scrambled
hash) are stored only on your device. They're encrypted with
AES-256-GCM using a key held in the Android Keystore, and excluded from Android cloud backups and
device-to-device transfers. "Settings → Remove all data" deletes them.

**What's sent over the internet.** RiggyIPTV connects to the addresses that come from the playlists
you add: your provider's server (to sign in and load channel lists and streams), the TV guide
address, and channel logos/posters listed by the provider.

**Add from phone.** Each TV has its own QR code and link. When someone uses it, the playlist details
are encrypted in their phone's browser with a key that only that TV holds, then passed through the
public relay ntfy.sh, which keeps the encrypted message for about 12 hours. The web page (GitHub
Pages) and the relay never see the login in readable form. The link itself is the permission to
send playlists to that TV; you can replace it in Settings at any time.

**Weather.** The Android and Fire TV home page can show the weather. It starts with the town your
device's time zone is named after; you can choose another town, or turn the weather off, in Settings.
The app asks our own small server (hosted by Netlify) for the forecast, giving only the town's rough
position (to about 10 km). The server passes that position, and nothing else, to the Norwegian
Meteorological Institute, and keeps no record of who asked. If our server can't help, the app asks the
institute itself in the same way. Whoever answers sees your IP address, as any web host does.

**Newer versions.** If you installed the Android or Fire TV app from a file (for example with
Downloader), it looks on GitHub once a day whether there's a newer version, and gets it from there when
you choose "Update now". Android then asks whether it may be installed. Nothing about you or your
device is sent; GitHub sees your IP address, as any web host does. Versions from an app store don't
do this.

**Connection check.** When you start it in Settings, it measures how fast your internet is with a test
file from Cloudflare (on an iPhone or iPad: from Apple), and your provider with the beginning of one of
its films. Nothing about you or your playlists is sent for it; whoever sends the test file sees your IP
address, as any web host does. On Android it also reads which kind of Wi-Fi the device is on and how
strong it is (not the network's name). What it finds out is only shown to you.

**VPN.** RiggyIPTV reads Android's network status to tell you whether a VPN is active. It doesn't
create VPN connections or see VPN traffic.

**Content.** RiggyIPTV doesn't provide any channels or media. You're responsible for using only
playlists you're authorised to access.

## iPhone and iPad app

The iPhone and iPad app follows the same rules: no accounts, advertising, analytics or tracking, and
nothing about you is collected by RiggyIPTV or sent to its developer.

- **Stored on your device only:** playlists (including any provider username and password),
  favourites, watch history, settings and the parental PIN (saved only as a scrambled hash). They're
  encrypted with a key kept in the iOS Keychain. "Settings → Erase everything" deletes them.
- **Your next iPhone:** from version 2.3.0 on, that encrypted data is part of your own iPhone backup,
  and a copy of its key is kept in your iCloud Keychain if you use that, so that your playlists,
  favourites and history are there again on a new iPhone. Both belong to you and are protected by Apple;
  neither can be seen by RiggyIPTV or its developer.
- **Your other iPhones and iPads:** from version 2.3.0 on, a playlist you add is offered on your other
  devices with RiggyIPTV, so that you don't have to type its login again, and a film or an episode you
  have begun goes on there from where you were. For that the playlist's login, the numbers of its
  favourites and what you have begun are kept in your iCloud Keychain, which only your own devices can
  read. You can turn this off in Settings; what was there is then removed.
- **Siri and iPhone search:** the names of your favourite channels and of your downloads are given to
  your iPhone's own search, so that you can find them there and ask Siri for a channel. This stays on
  your iPhone, leaves out hidden and locked categories, and can be turned off in Settings.
- **Downloads** for offline viewing are saved inside the app's own storage and are not backed up to
  iCloud. You can delete them in Downloads at any time; deleting the app removes them too.
- **Reminders** for TV programmes are local notifications scheduled on your device. Nothing is sent
  to a server.
- **Internet connections** go only to the addresses in the playlists you add (your provider, its TV
  guide, logos and posters), to YouTube if you tap a trailer, and to the ntfy.sh relay for "Add from
  your phone" as described above.
- **Send to your TV:** the app can send a playlist, with your favourites from it, to RiggyIPTV on your
  TV or another device. It's encrypted on your phone for that one device and passes through the same
  relay. The camera is used only to read the code that the other screen shows; no picture is kept or sent.
- **VPN:** the app only checks whether a VPN connection is active, to show you a VPN indicator.
- **AirPlay and picture in picture** are handled by iOS.

## Contact

Questions about privacy: bobbyrigzz@icloud.com
