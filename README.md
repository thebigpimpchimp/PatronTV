# PatronTV

A small Apple TV app for watching the Patreon posts your own memberships unlock. Personal use, not affiliated with Patreon.

Needs tvOS 18 or later.

## Install

1. Download `PatronTV-unsigned.ipa` from the [latest release](https://github.com/thebigpimpchimp/PatronTV/releases/latest).
2. Sign it with your own certificate and install it on the Apple TV with the tool you normally use.

Every push to `main` rebuilds the app. To build it yourself, open `PatronTV.xcodeproj` in Xcode 26, pick your team, change the bundle identifier and press Run.

## Sign in

- **On the TV:** type your Patreon email and password. If Patreon asks for a code, there's a step for it.
- **On your phone:** scan the code on the sign-in screen and type them there instead. It works in any phone's browser, with nothing to install.
- **With the Android app:** if Patreon asks for a CAPTCHA, or your account has no password, install the [phone app](https://github.com/thebigpimpchimp/PatronTV/releases/tag/phone-app). It opens Patreon's own sign-in page and passes the finished session to the TV. Google doesn't allow its sign-in button inside other apps, so use your email there.

You stay signed in until you sign out or Patreon ends the session.

### Where your details go

- Your password goes from the TV to `www.patreon.com` and is never saved.
- The session Patreon gives back is stored in the Apple TV's Keychain. If your signing tool blocks the Keychain, it's kept in the app's private storage instead.
- The phone page is served by the TV itself, only while the sign-in screen is showing. What you type is encrypted with a key that's in the QR code and never sent over the network. As the page itself isn't encrypted, someone who controls your router could tamper with it, so use a network you trust.
- The Android app only sends a session to an address on your home network, and clears everything from its browser afterwards.

## Features

- **Search** finds creators anywhere on Patreon and videos from the creators you follow. Each creator's page has its own search too.
- **Watch Later:** press and hold a video to save it, or use the bookmark button on Home or in the player.
- **Filter:** hide audio-only posts, and anything shorter or longer than you like.
- **Sort:** each creator's page can go newest, oldest, longest or shortest first, and remembers your choice.
- **Hide creators:** press and hold one, or use Settings > Choose Creators. Your memberships don't change.
- **Video quality:** choose one in Settings or in the player, which shows the quality that's really playing. It applies to video hosted by Patreon.

Saved videos and hidden creators are kept on the Apple TV, not on your Patreon account.

## What plays

| Post | What happens |
| --- | --- |
| Video or audio hosted by Patreon | Plays in the app and resumes where you left off |
| YouTube video | Opens in the YouTube app |
| Vimeo and other embeds | Shows a QR code to watch on your phone |
| Text, images, posts your tier doesn't include | Hidden |

## If something breaks

The app relies on Patreon's private web API, because the official one is for creators and doesn't offer a member's feed. Patreon can change it without notice. Every endpoint and field name is in `PatreonAPI.swift`.

The app identifies itself honestly and doesn't try to get past Patreon's bot protection. If that turns a request away, it says so.
