import SwiftUI

struct VisionScreen: View {
    @EnvironmentObject private var glasses: Glasses
    @Environment(\.dismiss) private var dismiss
    @State private var vision = VisionSession()
    @State private var key = ""
    @State private var saved = false
    @State private var keyError = false
    @State private var allowCellular = false
    @State private var freeProject = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Label("Aura Vision", systemImage: "eye").font(.largeTitle.bold())
                    Text(vision.status).font(.headline).foregroundStyle(.mint)
                    VisionNetworkStatus(pairing: glasses.pairing, active: vision.active)
                    if vision.active || vision.frames > 0 {
                        VStack(alignment: .leading, spacing: 12) {
                            if !vision.route.isEmpty { Label(vision.route, systemImage: "headphones") }
                            if vision.active && vision.frames == 0 { Text(glasses.status) }
                            if vision.active {
                                Button("Play test tone", systemImage: "speaker.wave.2") { vision.testAudio() }
                                    .buttonStyle(.bordered)
                                if !vision.local && vision.sent > 0 {
                                    Button("Describe now", systemImage: "eye") { vision.describe() }
                                        .buttonStyle(.bordered)
                                    if !vision.caption.isEmpty { Text(vision.caption).privacySensitive() }
                                }
                                Text("Headset volume \(vision.volume)%. Use the volume buttons during the call. Wait until playback ends to speak.")
                                    .font(.footnote)
                            }
                            LabeledContent("Elapsed", value: Duration.seconds(vision.seconds).formatted(.time(pattern: .minuteSecond)))
                            LabeledContent("Microphone input", value: vision.microphone ? "Detected" : "Waiting")
                            LabeledContent("Frames decoded", value: String(vision.frames))
                            if !vision.local {
                                LabeledContent("Frames sent", value: String(vision.sent))
                                LabeledContent("Reply audio bursts", value: String(vision.replies))
                                LabeledContent("Received / played", value: "\(vision.receivedBytes / 48) / \(vision.playedBytes / 48) ms")
                            }
                            Divider()
                            Text("While in background").font(.headline)
                            LabeledContent("Decoded", value: String(vision.backgroundFrames))
                            if !vision.local {
                                LabeledContent("Sent", value: String(vision.backgroundSent))
                                LabeledContent("Reply audio bursts", value: String(vision.backgroundReplies))
                            }
                            Text("Background includes switching apps. A send counts a socket write. Ask about a new object after locking to verify what Gemini sees.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }.monospacedDigit().padding().background(.mint.opacity(0.09), in: RoundedRectangle(cornerRadius: 18))
                    }
                    if !vision.active {
                        if !glasses.ready { Text("First connect to Meta AI from Aura Router.") }
                        Button("Test glasses locally", systemImage: "eyeglasses") {
                            Task { await vision.start(glasses, localOnly: true) }
                        }.buttonStyle(.bordered).controlSize(.large).disabled(!glasses.ready)
                        Text("Checks camera and headset for up to 90 seconds. No upload or recording.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Divider()
                        Text("Gemini Live 1").font(.title2.bold())
                        Text("Start requests a spoken description and sends headset audio and up to one glasses picture per second directly to Google, even while locked. Google may use free inputs for training and human review. Avoid private scenes and get consent.")
                        Link("Google’s terms", destination: URL(string: "https://ai.google.dev/gemini-api/terms")!)
                        if saved {
                            Label("Key saved on this iPhone", systemImage: "key")
                            Button("Forget key", role: .destructive) {
                                keyError = !VisionKey.remove()
                                saved = VisionKey.read() != nil
                                freeProject = false
                            }
                        } else {
                            Link("Get a free project key in AI Studio", destination: URL(string: "https://aistudio.google.com/api-keys")!)
                            SecureField("Paste Gemini API key", text: $key)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .textFieldStyle(.roundedBorder).privacySensitive()
                            Button("Save in iPhone Keychain") {
                                saved = VisionKey.save(key)
                                keyError = !saved
                                key = ""
                            }.disabled(key.isEmpty)
                        }
                        if keyError { Text("Check the key and unlock the iPhone, then retry.").foregroundStyle(.orange) }
                        Toggle("Allow cellular data for Gemini", isOn: $allowCellular)
                        Text(allowCellular ? "Mobile data charges may apply." : "Cellular blocked for Gemini. If the glasses use their hotspot, the internet connection may fail.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Toggle("I verified billing is off for this key’s project", isOn: $freeProject)
                        Text("Aura cannot check billing. Use a free project only. Calls stop after 30 minutes or sooner if the connection fails.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Text("Stay seated for this test. Vision can miss objects and misread text. Never use it for navigation or safety decisions.")
                        .foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).padding()
            }
            .safeAreaInset(edge: .bottom) {
                if vision.active {
                    Button(role: .destructive) { vision.stop() } label: {
                        Label("Stop Vision", systemImage: "stop.fill").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).controlSize(.large).padding()
                } else {
                    Button { Task { await vision.start(glasses, localOnly: false, allowCellular: allowCellular) } } label: {
                        Label("Start Gemini Live", systemImage: "waveform").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).foregroundStyle(.black).controlSize(.large).padding()
                        .disabled(!saved || !freeProject || !glasses.ready)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { vision.stop(); dismiss() }
                }
            }
            .onAppear { saved = VisionKey.read() != nil }
            .onDisappear { key = ""; vision.stop() }
        }
        .overlay { AwarePairingPanel(pairing: glasses.pairing) }
    }
}
