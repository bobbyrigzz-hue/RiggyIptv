# RiggyIPTV privacy policy

RiggyIPTV is a free media player. It has no user accounts, advertising, analytics or tracking.

**What's stored, and where.** The playlists you add (including any provider username and password),
your favourites, watch history and settings are stored only on your device. They're encrypted with
AES-256-GCM using a key held in the Android Keystore, and excluded from Android cloud backups and
device-to-device transfers. "Settings → Remove all data" deletes them.

**LG TVs (webOS).** The LG app keeps the same information in the app's own storage on the TV. webOS
web apps have no hardware key store, so there it isn't additionally encrypted by RiggyIPTV.
"Settings → Remove all data" or uninstalling the app deletes it. The VPN section below doesn't apply.

**What's sent over the internet.** RiggyIPTV connects to the addresses that come from the playlists
you add: your provider's server (to sign in and load channel lists and streams), the TV guide
address, and channel logos/posters listed by the provider.

**Add from phone.** Each TV has its own QR code and link. When someone uses it, the playlist details
are encrypted in their phone's browser with a key that only that TV holds, then passed through the
public relay ntfy.sh, which keeps the encrypted message for about 12 hours. The web page (GitHub
Pages) and the relay never see the login in readable form. The link itself is the permission to
send playlists to that TV; you can replace it in Settings at any time.

**LG TV app.** On LG webOS TVs the same data is kept in the app's own private storage on the TV (webOS keeps each app's storage separate; it isn't encrypted with a hardware key, because webOS doesn't offer one to apps). It isn't sent anywhere except the addresses described above. "Settings → Remove all data" deletes it, and uninstalling the app removes it too. The LG app has no VPN feature.

**VPN.** RiggyIPTV reads Android's network status to tell you whether a VPN is active. It doesn't
create VPN connections or see VPN traffic.

**Content.** RiggyIPTV doesn't provide any channels or media. You're responsible for using only
playlists you're authorised to access.
