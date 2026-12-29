# Aura Dot

An experimental voice router for iPhone, Meta glasses and Apple Shortcuts. Build it yourself with SwiftUI and Meta Wearables DAT 1.2.0. No app server or paid model API is needed. You need your own accounts and any access required by your chosen assistants.

## What happens when you say “Hey Meta, open Aura Dot”

1. Meta recognizes the registered app name and sends a LaunchApp event. Try “Hey Meta, start Aura Dot” or “Hey Meta, open the Aura Dot app” if the shorter phrase is missed.
2. Aura acknowledges the launch and waits until its iPhone scene is active. Pending requests expire after 12 seconds. A short cooldown suppresses duplicate launches.
3. By default, Aura runs your Dot shortcut. Turn on **Ask for a destination** to listen for a second phrase instead. Say “Dots,” “Duet,” “Gemini Live” or “Muse” after the app opens. DAT 1.2.0 supplies a device identifier and response handle, without a transcript of your command.

Start with an awake, unlocked iPhone. Voice launch is experimental. An iOS prompt, a suspended app or a locked phone can interrupt the handoff. Launch history reports whether iOS accepted the URL. Only the destination app can confirm a call actually started.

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
xcrun swiftc Sources/Route.swift Tests/main.swift -o /tmp/aura-tests && /tmp/aura-tests
xcodebuild -project Aura.xcodeproj -scheme Aura -configuration Debug -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

## Privacy and limitations

The app keeps preferences locally and a short in-memory history without device IDs, speech or URLs. Optional speech recognition can use Apple servers when offline recognition is unavailable. Camera preview does not save frames. Meta SDK analytics opt-out is enabled.

The Gemini screen-sharing experiment is manual. Start sharing inside Gemini Live, return to Aura and show the test card before using the optional preview. The entire screen may be shared, including notifications. Get consent and stop the broadcast separately from the preview. Aura has no direct video connection to Dot or Gemini.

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
