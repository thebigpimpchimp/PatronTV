# PatronTV

A small tvOS app for watching the Patreon posts your own memberships unlock. Personal use, not affiliated with Patreon.

Needs an Apple TV on tvOS 17 or later. There are no packages to install.

## Install without Xcode

GitHub builds the app on one of its Macs and gives you an unsigned `.ipa` to sign.

1. Create a private GitHub repository and push the contents of this folder to its `main` branch. Include the hidden `.github` folder.
2. Open the repository's Actions tab and wait for "Build unsigned IPA" to finish.
3. Open that run and download `PatronTV-unsigned` under Artifacts. Unzip it to get `PatronTV-unsigned.ipa`.
4. Sign the IPA with your own certificate and install it on the Apple TV with the tool you normally use.

## Install with Xcode 16 or later

1. Open `PatronTV.xcodeproj`.
2. Select the PatronTV target, then Signing & Capabilities. Pick your team and change the bundle identifier from `com.example.PatronTV` to one of your own.
3. On the Apple TV, open Settings > Remotes and Devices > Remote App and Devices. In Xcode, pair it under Window > Devices and Simulators.
4. Choose the Apple TV as the run destination and press Run.

## Sign in

tvOS has no web view, so the app uses the session from your browser.

1. On your computer, sign in at patreon.com.
2. Open developer tools and find the cookies for `www.patreon.com`. That's under Application in Chrome and Edge, and Storage in Safari and Firefox.
3. Copy the value of `session_id`.
4. Select the field on the TV and paste from the keyboard prompt on your iPhone. If you copied it on a Mac with the same Apple Account, it's already on your iPhone's clipboard.

Treat `session_id` like a password: anyone who has it is signed in as you. The app stores it in the Apple TV's Keychain and sends it only to `www.patreon.com`. Signing out of Patreon in that browser ends the session here too.

In the Simulator, set `PATREON_SESSION_ID` as an environment variable in the scheme (Product > Scheme > Edit Scheme > Run > Arguments) and run once. Then remove it, because Xcode saves it in the project folder.

## What plays

| Post | What happens |
| --- | --- |
| Video or audio hosted by Patreon | Plays in the app and resumes where you left off |
| YouTube video | Opens in the YouTube app |
| Vimeo and other embeds | Shows a QR code to open the post on your phone |
| Text, images, posts your tier doesn't include | Hidden |

## If something breaks

The app relies on Patreon's private web API, because the official one is for creators and doesn't offer a member's feed. Patreon can change it without notice. Every endpoint and field name is in `PatreonAPI.swift`, and debug builds print each request's status to the Xcode console.

- "Patreon’s bot protection turned this request away": Cloudflare refused the request. The app identifies itself honestly and doesn't try to get past that check.
- Everything signed out: copy a fresh `session_id`.
- A creator's videos are missing: set a breakpoint in `parsePost`, inspect that post's `attributes`, then adjust `playableFile` or `embeddedMedia`.
