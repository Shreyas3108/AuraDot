# Aura Router · Aura Dot for iPhone

Route a spoken choice from Meta glasses to an Apple shortcut. The open-source shortcut router needs no Aura server, subscription or model API key. The optional Aura Vision experiment uses your own Google project. You provide the glasses, iPhone, signing credentials and any services your shortcuts use.

## How it works

1. Say **“Hey Meta, open Aura Dot”** or **“Hey Meta, start Aura Dot”**. Use the app name configured in your Meta project. The router screen is called Aura Router.
2. With **Ask for a destination** on, wait for **“Which shortcut?”**, then say one saved name. The starter choices are **Dots**, **Duet**, **Gemini** and **Muse**. You have about five seconds. An unmatched or ambiguous answer runs nothing.
3. Aura opens the selected shortcut in Apple Shortcuts. For example, a shortcut can start a call with your personal Dot. To skip the question, switch off **Ask for a destination** and choose a direct shortcut. Existing direct-mode preferences are preserved.
4. Test without Meta by tapping the microphone or using **Ask for a shortcut** in Apple Shortcuts. You can assign that action to the Action Button or try **“Siri, ask Aura Dot for a shortcut.”** First allow speech recognition and microphone access on your iPhone.

Start with an unlocked iPhone. The glasses must deliver a launch event and Aura must become active before it can listen or hand off. A visible listener does not guarantee that Meta can foreground the app. Locked and background launches need device testing. Launch history reports whether iOS accepted a URL. Check the destination itself to verify a call.

## Aura Vision · experimental locked-phone test

**Start unlocked.** Enable camera streaming on the Meta integration and confirm the local preview first. End screen sharing and stop preview. Wear the glasses, select them for Bluetooth calls and connect your iPhone to your usual Wi-Fi.

On supported devices running iOS 26.5 or later, the [experimental Wi-Fi Aware feature](https://github.com/meta/meta-wearables-dat-ios/blob/main/CHANGELOG.md) lets the glasses stream video without replacing your usual Wi-Fi connection. During the first local test, remember the code displayed in Aura, tap **Pair glasses** and finish the iPhone pairing prompt. Only confirm your own glasses. The prompt expires in about a minute. Skipping pairing, incompatible hardware or a failed attempt may cause Meta to offer the glasses hotspot. Decline the hotspot prompt for a Wi-Fi Aware test.

**Internet route** shows the default iPhone network. It cannot identify the private camera transport. Check for successful pairing, a growing decoded count and a working Gemini call while still on Wi-Fi. Leave **Allow cellular data for Gemini** off to exclude mobile data for that call. Enabling it permits the older hotspot plus cellular setup and may incur charges. This toggle affects only Aura’s Gemini session.

1. In **Aura Vision**, tap **Test glasses locally**. Verify the headset name and wait for fresh pictures. Lock the phone for 20 seconds while seated. Unlock, stop, and check that the background decoded count increased. This local check exercises the microphone and camera for up to 90 seconds without connecting to Google.
2. Use a dedicated [AI Studio](https://aistudio.google.com/api-keys) project with Gemini Live 1 access and billing **off**. Save your own key in Aura Vision. Aura stores it in the unlocked-only, device-local iOS Keychain. Tap **Forget key** to delete it. Revoke it in AI Studio if compromised. Never ship a shared key in an app. Free eligibility and [quota](https://aistudio.google.com/rate-limit) depend on the project. Aura cannot enforce billing settings.
3. Get consent first. Avoid private scenes, personal information, bystanders and sensitive conversations. [Google’s free service terms](https://ai.google.dev/gemini-api/terms) allow human review and product improvement. Only use this developer prototype where eligible. Vision can miss things or make mistakes. Keep your usual mobility aids. Never rely on it for safe movement, crossing roads or medical decisions.
4. Tap **Start Gemini Live**. Listen for a local tone, then an automatic short description from Gemini. **Play test tone** checks output independently. **Describe now** requests another description without microphone input. The microphone stream sends silence during reply playback to limit feedback. Wait for the reply to finish before asking about an ordinary object. After hearing an answer, lock the phone, change the object, wait a few seconds and ask what changed without naming the object. Confirm the new answer in the glasses. Unlock and tap **Stop Vision**. Calls are capped at 30 minutes for testing and can end sooner. If disconnected, return to Aura and start again.
5. Check background counts. Decoded counts sampled JPEGs. Sent counts completed WebSocket writes, which cannot establish what the model saw. Reply audio bursts count groups of returned PCM chunks separated by a second. Received and played durations measure PCM bytes received and reported played by iOS. Only the wearer can confirm audibility. Model captions, when available, clear on stop. Background includes app switching. Only a fresh, correct spoken answer after locking tests the whole path.

Vision uses the [Meta SDK’s compressed HEVC stream](https://github.com/meta/meta-wearables-dat-ios/blob/main/CHANGELOG.md), VideoToolbox and CPU rendering. It sends up to one scaled JPEG per second and mono 16 kHz headset audio directly to [Gemini Live Interactions](https://aistudio.google.com/docs/live-api/live-interactions), and plays 24 kHz replies. No screen broadcast, Aura server or local media files. The app requests background audio for this active conversation. It stops on stale video or headset loss. The 30-minute cap is an app limit. Background execution and free API availability can vary. Cellular data charges can apply.

## Build your shortcut library

- In **Routes → New shortcut**, enter the exact Apple shortcut name. Add one spoken alias per line. Tap **Done**, then **Save**. Swipe to remove a mapping without deleting the underlying Apple shortcut. The original Dot mapping stays available for existing users.
- In **Routes → Import names**, paste one name per line. With a synced Mac, run `shortcuts list | pbcopy` and use Universal Clipboard to paste on the phone. Importing names never runs a shortcut. Open each new entry to opt it into voice control. Leave sensitive actions tap-only.
- If a shortcut opens an app but fails to start the intended session, check the action inside Apple Shortcuts. A Gemini launch does not share the glasses camera.

## Setup

1. Create shortcuts on iPhone and test them individually. For **Call Dot**, choose ChatGPT’s Dot action, your personal Dot and Call mode. For **Open Claude Duet**, **Open Gemini Live** and **Open Muse**, use a voice action if available. Open App is a fallback that launches the app only. Shortcut names are editable under **Routes**.
2. Open Aura.xcodeproj in Xcode 26.4 or newer. Allow Swift Package Manager to resolve the pinned Meta SDK. Target a physical iPhone with iOS 17.2 or later. Use a developer team with access to Associated Domains, Hotspot Configuration and [Wi-Fi Aware](https://developer.apple.com/documentation/wifiaware/adopting-wi-fi-aware) (Subscribe) and enable iOS Developer Mode for local installation.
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
xcrun swiftc Sources/Route.swift Sources/ShortcutRoute.swift Sources/LiveProtocol.swift Tests/main.swift -o /tmp/aura-tests && /tmp/aura-tests
xcrun swiftc Sources/VisionFrames.swift Tests/Media/main.swift -o /tmp/aura-media && /tmp/aura-media
xcodebuild -project Aura.xcodeproj -scheme Aura -configuration Debug -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

## Privacy and limitations

The app keeps shortcut mappings locally and a short in-memory history without device IDs, speech or URLs. An optional developer build flag, `AURA_LAUNCH_TRACE`, writes up to 60 recent status events to the app cache and development console. The cache is replaced at the next traced launch. It contains no shortcut names, URLs, device identifiers, audio, transcripts or camera images. Optional speech recognition can use Apple servers when offline recognition is unavailable. Camera preview does not save frames. Meta SDK analytics opt-out is enabled.

Verify the local camera first in **Ray-Ban preview**. Wear the glasses and keep Aura active. If Meta grants permission before it can select a camera, Aura waits up to ten seconds for a connected device and retries temporary eligibility failures. When there is one connected pair, Aura can select it explicitly. With multiple pairs it waits for Meta to choose. If selection times out, check wear detection, open the arms and end other camera sessions before retrying. Approve access in Meta AI, return to Aura, and allow Local Network if prompted. Stop the preview before switching apps. The Gemini screen-sharing experiment is manual. Start sharing inside Gemini Live, return to Aura and show the test card before using the optional preview. The entire screen may be shared, including notifications. Get consent and stop the broadcast separately from the preview. The preview and shortcuts are separate from Aura Vision.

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
