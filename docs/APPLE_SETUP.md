# RiggyIPTV on iPhone, iPad and Apple TV — setup (no Mac needed)

GitHub builds the Apple app on its own Mac machines. You only need an Apple Developer account and
four GitHub secrets. Everything below can be done from an iPhone browser.

## 1. Join the Apple Developer Program

1. Go to **developer.apple.com/programs/enroll** and sign in with your Apple ID.
2. Enrol as an **Individual** (your name is shown as the seller) or an **Organisation** (needs a free
   D-U-N-S number; the company name is shown).
3. Pay the yearly fee. Approval usually takes a day or two.

## 2. Find your Team ID

developer.apple.com → **Account** → **Membership details** → copy the 10-character **Team ID**.

## 3. Create the app record

1. Go to **appstoreconnect.apple.com** → **Apps** → **+** → **New App**.
2. Platforms: tick **iOS** and **tvOS**.
3. Name: `RiggyIPTV` (if it's taken, try `RiggyIPTV Player`).
4. Bundle ID: choose **com.riggyiptv.app**. If it isn't in the list, first register it at
   developer.apple.com → **Certificates, IDs & Profiles** → **Identifiers** → **+** → **App IDs** →
   **App**, Bundle ID **Explicit** = `com.riggyiptv.app`.
5. SKU: anything, e.g. `riggyiptv`.

## 4. Make an App Store Connect API key (lets GitHub upload builds)

1. appstoreconnect.apple.com → **Users and Access** → **Integrations** → **App Store Connect API**.
2. **Team Keys** → **+**. Name `GitHub`, Access **App Manager** → **Generate**.
3. Note the **Key ID** and the **Issuer ID** shown above the list.
4. **Download** the key (a `.p8` file). Apple lets you download it only once — keep it safe.

## 5. Add the four GitHub secrets

GitHub → the RiggyIptv repository → **Settings** → **Secrets and variables** → **Actions** →
**New repository secret**, four times:

| Name            | Value                                                                 |
|-----------------|-----------------------------------------------------------------------|
| `APPLE_TEAM_ID` | the Team ID from step 2                                               |
| `ASC_KEY_ID`    | the Key ID from step 4                                                |
| `ASC_ISSUER_ID` | the Issuer ID from step 4                                             |
| `ASC_KEY_P8`    | open the .p8 file (Files app → share → copy) and paste all of its text, including the BEGIN/END lines |

Never post these anywhere else; they let anyone upload apps to your account.

## 6. Start a build

GitHub → **Actions** → **Build RiggyIPTV for iPhone and Apple TV** → **Run workflow**.
About 20 minutes later both builds appear in App Store Connect → your app → **TestFlight**
(Apple checks each build for a few minutes first).

## 7. Install on your iPhone and Apple TV with TestFlight

1. App Store Connect → your app → **TestFlight** → **Internal Testing** → **+** → add yourself.
2. On the iPhone, install **TestFlight** from the App Store, open the invite email, tap **Accept**.
3. On the Apple TV, install **TestFlight** from its App Store; signed in with the same Apple ID, the
   app is listed there.

Every later change pushed to GitHub uploads a new test build automatically.

## 8. Submitting to the App Store (when you're happy with it)

App Store Connect → your app → fill in description, screenshots, privacy details (RiggyIPTV collects
no data), and choose the TestFlight build → **Add for Review**. Notes for the reviewer should say the
app is a player with no content, and include a demo playlist link you're allowed to share (Apple
needs something to test with).
