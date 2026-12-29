# Aura Router · Aura Dot for iPhone

Route a spoken choice from Meta glasses to an Apple shortcut. Aura is open source and runs without an Aura server, subscription or model API key. You provide the glasses, iPhone, signing credentials and any services your shortcuts use.

## How it works

1. Say **“Hey Meta, open Aura Dot”** or **“Hey Meta, start Aura Dot”**. Use the app name configured in your Meta project. The router screen is called Aura Router.
2. With **Ask for a destination** on, wait for **“Which shortcut?”**, then say one saved name. The starter choices are **Dots**, **Duet**, **Gemini** and **Muse**. You have about five seconds. An unmatched or ambiguous answer runs nothing.
3. Aura opens the selected shortcut in Apple Shortcuts. For example, a shortcut can start a call with your personal Dot. To skip the question, switch off **Ask for a destination** and choose a direct shortcut. Existing direct-mode preferences are preserved.
4. Test without Meta by tapping the microphone or using **Ask for a shortcut** in Apple Shortcuts. You can assign that action to the Action Button or try **“Siri, ask Aura Dot for a shortcut.”** First allow speech recognition and microphone access on your iPhone.

Start with an unlocked iPhone. The glasses must deliver a launch event and Aura must become active before it can listen or hand off. A visible listener does not guarantee that Meta can foreground the app. Locked and background launches need device testing. Launch history reports whether iOS accepted a URL. Check the destination itself to verify a call.

## Build your shortcut library

- In **Routes → New shortcut**, enter the exact Apple shortcut name. Add one spoken alias per line. Tap **Done**, then **Save**. Swipe to remove a mapping without deleting the underlying Apple shortcut. The original Dot mapping stays available for existing users.
- In **Routes → Import names**, paste one name per line. With a synced Mac, run `shortcuts list | pbcopy` and use Universal Clipboard to paste on the phone. Importing names never runs a shortcut. Open each new entry to opt it into voice control. Leave sensitive actions tap-only.
- If a shortcut opens an app but fails to start the intended session, check the action inside Apple Shortcuts. A Gemini launch does not share the glasses camera.

## Setup

1. Create shortcuts on iPhone and test them individually. For **Call Dot**, choose ChatGPT’s Dot action, your personal Dot and Call mode. For **Open Claude Duet**, **Open Gemini Live** and **Open Muse**, use a voice action if available. Open App is a fallback that launches the app only. Shortcut names are editable under **Routes**.
2. Open Aura.xcodeproj in Xcode 26.4 or newer. Allow Swift Package Manager to resolve the pinned Meta SDK. Target a physical iPhone with iOS 17.2 or later. Use a developer team with access to Associated Domains and Hotspot Configuration and enable iOS Developer Mode for local installation.
3. Copy Local.example.xcconfig to Local.xcconfig. Use your unique bundle ID, Apple Team ID and HTTPS domain without the scheme. Never commit local settings or share a signed build containing your configuration.
4. Host an [Apple association file](https://developer.apple.com/documentation/xcode/supporting-associated-domains) at https://YOUR-DOMAIN/.well-known/apple-app-site-association without redirects. Replace the placeholders in this example.

```json
{
  "applinks": {
    "details": [{
      "appIDs": ["TEAMID.org.example.AuraDot"],
      "components": [{"/": "/auradot/callback"}, {"/": "/auradot/callback/*"}]
    }]
  }
}
```

5. Register a mobile app integration in [Meta Wearables Developer Center](https://wearables.developer.meta.com/). Use the matching identifiers and https://YOUR-DOMAIN/auradot/callback. Enable Voice invocation and, if desired, Camera stream. Put the application ID and the full client token from Configuration in Local.xcconfig. These are embedded in your app at build time.
6. Complete the required individual or business verification. Create a version, assign it to Beta when Ready, invite your glasses account and accept the invitation. Public review is separate. Turn off Meta AI Developer Mode before registering with this Beta.
7. Run Aura from Xcode. Test the Dot tile. Tap **Connect with Meta AI**, approve the connection and verify the Beta and **Launch with Hey Meta** in app connections. Give the glasses time to sync. Test with Aura visible, then in the background. Check microphone and speaker routing. Never test while driving.

## Local checks

```sh
xcrun swiftc Sources/Route.swift Sources/ShortcutRoute.swift Tests/main.swift -o /tmp/aura-tests && /tmp/aura-tests
xcodebuild -project Aura.xcodeproj -scheme Aura -configuration Debug -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

## Privacy and limitations

The app keeps shortcut mappings locally and a short in-memory history without device IDs, speech or URLs. An optional developer build flag, `AURA_LAUNCH_TRACE`, writes up to 60 recent status events to the app cache and development console. The cache is replaced at the next traced launch. It contains no shortcut names, URLs, device identifiers, audio, transcripts or camera images. Optional speech recognition can use Apple servers when offline recognition is unavailable. Camera preview does not save frames. Meta SDK analytics opt-out is enabled.

Verify the local camera first in **Ray-Ban preview**. Wear the glasses and keep Aura active. If Meta grants permission before it can select a camera, Aura waits up to ten seconds for a connected device and retries temporary eligibility failures. When there is one connected pair, Aura can select it explicitly. With multiple pairs it waits for Meta to choose. If selection times out, check wear detection, open the arms and end other camera sessions before retrying. Approve access in Meta AI, return to Aura, and allow Local Network if prompted. Stop the preview before switching apps. The Gemini screen-sharing experiment is manual. Start sharing inside Gemini Live, return to Aura and show the test card before using the optional preview. The entire screen may be shared, including notifications. Get consent and stop the broadcast separately from the preview. Aura has no direct video connection to Dot or Gemini.

[Project and privacy information](https://shreyas3108.github.io/auradot/) · [Voice invocation guide](https://wearables.developer.meta.com/docs/develop/dat/voice-invocations/)

## License

[MIT](LICENSE) applies to the project code. The [Meta SDK](https://github.com/meta/meta-wearables-dat-ios) is resolved separately under its own terms. Independent project, unaffiliated with the app and device providers.

## Troubleshooting Meta registration

For a private Beta, keep Meta AI Developer Mode off. [Meta's guide](https://wearables.developer.meta.com/docs/develop/dat/set-up-release-channels/) says accepting the invitation normally selects the private channel automatically. Its screenshot shows **Release channel** on a connected app’s details screen. Under **Settings → App connections**, open Aura Dot if listed and check the channel there. If registration has never completed, the app may be absent. Skip this check and confirm enrollment under **Currently testing** in the [tester portal](https://wearables.meta.com/invites).

If Meta AI offers a way to start the connection there, Aura can handle that [registration request](https://wearables.developer.meta.com/docs/develop/dat/build-integration-ios/) too. Tap **Continue** only for a request you initiated. **Decline** cancels the request locally. This route depends on Meta AI offering and delivering the link. It cannot resolve a refusal before the handoff.

The separate **Aura Link** diagnostic target configuration uses a custom callback and Meta app ID zero. It can test the glasses connection independently of the HTTPS Beta callback. A running listener confirms that the SDK started the stream. Meta matches spoken names to the configured integration, so use the **Aura Dot** Beta for the voice test. Keep your usual Aura Dot build installed. Choose a separate bundle identifier under your developer team.

```sh
xcodebuild -project Aura.xcodeproj -scheme Aura -configuration Debug \
  -destination 'generic/platform=iOS' -xcconfig Diagnostics/LinkTest.xcconfig \
  AURA_TEST_BUNDLE_ID=org.example.AuraDot.LinkTest build
```

Install the resulting AuraLink.app with Xcode. Use [Meta's account verification instructions](https://wearables.developer.meta.com/docs/develop/verification/) to designate the personal test account, then enable Developer Mode inside Meta AI. Meta allows only one Developer Mode app registration at a time. Connecting another can replace an existing developer connection.

Tap **Connect with Meta AI** in Aura Link. Its diagnostic console prints registration state codes and whether a callback arrived. If this works while the Beta fails, recheck the Beta account, associated domain, callback and saved project credentials. If both fail inside Meta AI, check [device compatibility](https://wearables.developer.meta.com/docs/develop/dat/version-dependencies/), the glasses connection and the Meta AI account. Return to the Beta by turning off Meta AI Developer Mode and connecting in Aura Dot.
