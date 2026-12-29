import SwiftUI


@main
struct AuraApp: App {
    @StateObject private var glasses = Glasses()
    var body: some Scene {
        WindowGroup {
            Home()
                .environmentObject(glasses)
                .preferredColorScheme(.dark)
                .tint(.mint)
                .task { await glasses.monitor() }
                .onOpenURL { url in Task { await glasses.callback(url) } }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL { Task { await glasses.callback(url) } }
                }
        }
    }
}

struct Home: View {
    @StateObject private var voice = Voice()
    @Environment(\.openURL) var openURL
    @Environment(\.scenePhase) var phase
    @EnvironmentObject var glasses: Glasses
    @StateObject private var meta = MetaLaunch()
    @AppStorage("voiceRouter") private var router = false
    @State private var awaitingReturn = false
    @State private var editor = false
    @State private var preview = false
    @State private var version = 0
    let icons = ["circle.dotted", "waveform", "bubble.left.and.bubble.right", "sparkles"]
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    #if AURA_LINK_TEST
                    Text("Aura Link").font(.largeTitle.bold())
                    Text("Developer Mode connection test").foregroundStyle(.orange)
                    #else
                    Text("Aura Dot").font(.largeTitle.bold())
                    #endif
                    VStack(alignment: .leading, spacing: 10) {
                        #if AURA_LINK_TEST
                        Label("Glasses connection test", systemImage: "eyeglasses").font(.headline)
                        Text("For voice launch, join the Aura Dot Beta, turn off Developer Mode in Meta AI, then connect in Aura Dot.")
                            .font(.footnote)
                        #else
                        Label("Hey Meta, open Aura Dot", systemImage: "eyeglasses").font(.headline)
                        #endif
                        Text(glasses.needsDecision ? "Connect to Meta AI? Continue only if you requested this connection." :
                                (glasses.ready ? meta.state : glasses.status)).font(.footnote).foregroundStyle(.secondary)
                        if !meta.lastResult.isEmpty { Text(meta.lastResult).font(.footnote) }
                        if glasses.needsDecision {
                            HStack(spacing: 20) {
                                Button("Continue") { Task { await glasses.answerRegistration(allow: true) } }
                                    .buttonStyle(.borderedProminent)
                                Button("Decline") { Task { await glasses.answerRegistration(allow: false) } }
                            }
                        } else if glasses.ready {
                            Button("Reconnect voice") { meta.reconnect() }
                        } else {
                            Button("Connect with Meta AI") { Task { await glasses.register() } }
                                .disabled(!glasses.canRegister)
                            #if !AURA_LINK_TEST
                            if glasses.waitingForMeta {
                                Text("Keep Meta AI Developer Mode off for Beta. If Aura Dot appears in Meta AI under Settings → App connections, open it to check Release channel. You can skip this check if the app isn’t listed.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            #endif
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding()
                        .background(.mint.opacity(0.09), in: RoundedRectangle(cornerRadius: 18))
                    Toggle("Ask for a destination", isOn: $router)
                        .font(.headline)
                    Text(router ? "After Aura opens, say Dots, Duet, Gemini Live or Muse." : "A glasses launch goes straight to your Dot shortcut.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button {
                        if voice.listening { voice.cancel() } else { listen() }
                    } label: {
                        Label(voice.listening ? "Cancel listening" : "Say a name",
                              systemImage: voice.listening ? "stop.fill" : "mic.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(10)
                    }.buttonStyle(.borderedProminent).foregroundStyle(.black)
                    Text(voice.note.isEmpty ? "Dot, Claude, Muse or Gemini" : voice.note)
                        .font(.subheadline).foregroundStyle(.secondary)
                    VStack(spacing: 0) {
                        ForEach(Array(Route.allCases.enumerated()), id: \.offset) { index, route in
                            Button { launch(route) } label: {
                                HStack(spacing: 16) {
                                    Image(systemName: icons[index]).font(.title2).frame(width: 32).foregroundStyle(.mint)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(route.rawValue).font(.headline)
                                        Text(route.shortcut).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.up.right").foregroundStyle(.secondary)
                                }.padding().contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            if index < 3 { Divider().padding(.leading, 64) }
                        }
                    }.id(version).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 20))
                    Button { voice.cancel(); preview = true } label: {
                        HStack {
                            Label("Ray-Ban preview", systemImage: "eyeglasses").font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right")
                        }.padding().background(.mint.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                    }
                    DisclosureGroup("Launch history") {
                        ForEach(meta.events.indices, id: \.self) { index in
                            Text(meta.events[index]).font(.caption.monospacedDigit())
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    Text("Set up matching shortcuts under Routes. History clears when the app quits.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.padding(20)
            }
            .navigationTitle("Aura").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Routes") { voice.cancel(); editor = true } }
            .sheet(isPresented: $editor, onDismiss: { version += 1 }) { SettingsView() }
            .fullScreenCover(isPresented: $preview) { PreviewScreen() }
            .task(id: glasses.ready) { if glasses.ready { await meta.watch() } }
            .onChange(of: meta.update) { _, _ in consumeIntent() }
            .onChange(of: phase) { _, state in
                meta.record("Scene " + String(describing: state))
                if state == .active {
                    if awaitingReturn { meta.record("Returned to Aura"); awaitingReturn = false }
                    meta.reconnect(force: false)
                    consumeIntent()
                }
                if state == .background { voice.cancel() }
            }
        }
    }
    func consumeIntent() {
        guard glasses.ready, meta.shouldLaunch(active: phase == .active) else { return }
        if preview {
            glasses.stop()
            preview = false
        }
        editor = false
        if router {
            meta.lastResult = "Voice router selected"
            listen()
        } else {
            meta.lastResult = "Requesting Dot…"
            launch(.dot)
        }
    }

    func listen() { Task { await voice.listen(launch) } }
    func launch(_ route: Route) {
        voice.cancel()
        guard let url = Route.url(route.shortcut) else { editor = true; return }
        guard phase == .active else { meta.lastResult = "Unlock your phone and repeat."; return }
        meta.record("Requesting " + route.rawValue)
        awaitingReturn = true
        openURL(url) { ok in
            if !ok { awaitingReturn = false }
            meta.lastResult = ok ? "Sent to Shortcuts · " + route.rawValue : "Could not open Shortcuts. Check Routes."
            meta.record(ok ? "iOS accepted URL" : "iOS declined URL")
        }
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) var dismiss
    @State private var names = Route.allCases.map(\.shortcut)
    var body: some View {
        NavigationStack {
            Form {
                Section("Shortcut names") {
                    ForEach(Route.allCases.indices, id: \.self) { i in
                        VStack(alignment: .leading) {
                            Text(Route.allCases[i].rawValue).font(.caption).foregroundStyle(.secondary)
                            TextField("Shortcut name", text: $names[i]).autocorrectionDisabled()
                        }
                    }
                }
                Section("In Apple Shortcuts") {
                    Text("Use the exact name of your shortcut with ChatGPT’s Dot action in Call mode. For each other name, create a shortcut with Open App and select the matching app. Substitute a voice action if available.")
                    Link("Open Shortcuts", destination: URL(string: "shortcuts://")!)
                    Text("For glasses launch, register the name Aura Dot on a Meta Beta release channel. Enable Launch with Hey Meta. Turn on Ask for a destination to choose by voice.")
                }
            }.navigationTitle("Routes")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        for (i, route) in Route.allCases.enumerated() { route.shortcut = names[i] }
                        dismiss()
                    }.disabled(names.contains { Route.url($0) == nil })
                }
            }
        }
    }
}
