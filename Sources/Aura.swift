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
                .task { await glasses.monitorPairing() }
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
    @AppStorage("voiceRouter") private var router = true
    @State private var awaitingReturn = false
    @State private var editor = false
    @State private var preview = false
    @State private var vision = false
    @State private var routes = ShortcutRoute.load()
    @AppStorage("askAuraAt") private var askAt: Double = 0
    @AppStorage("directRoute") private var directID = Route.dot.id
    private var direct: ShortcutRoute? { routes.first { $0.id == directID } }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    #if AURA_LINK_TEST
                    Text("Aura Link").font(.largeTitle.bold())
                    Text("Developer Mode connection test").foregroundStyle(.orange)
                    #else
                    Text("Aura Router").font(.largeTitle.bold())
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
                    Button { voice.cancel(); vision = true } label: {
                        HStack {
                            Label("Aura Vision", systemImage: "eye").font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right").accessibilityHidden(true)
                        }.padding().background(.mint.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                    }
                    Toggle("Ask for a destination", isOn: $router)
                        .font(.headline)
                    if router {
                        Text("Wait for “Which shortcut?” and say a saved name.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Picker("Launch immediately", selection: $directID) {
                            ForEach(routes) { route in Text(route.name).tag(route.id) }
                        }
                    }
                    Button {
                        if voice.listening { voice.cancel() } else { listen() }
                    } label: {
                        Label(voice.listening ? "Cancel listening" : "Say a name",
                              systemImage: voice.listening ? "stop.fill" : "mic.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(10)
                    }.buttonStyle(.borderedProminent).foregroundStyle(.black)
                    Text(voice.note.isEmpty ? routes.filter(\.enabled).map(\.name).joined(separator: " · ") : voice.note)
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button { voice.cancel(); preview = true } label: {
                        HStack {
                            Label("Ray-Ban preview", systemImage: "eyeglasses").font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right")
                        }.padding().background(.mint.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                    }
                    VStack(spacing: 0) {
                        ForEach(routes) { route in
                            Button { launch(route) } label: {
                                HStack(spacing: 16) {
                                    Image(systemName: route.icon).font(.title2).frame(width: 32).foregroundStyle(.mint)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(route.name).font(.headline)
                                        Text(route.shortcut).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if !route.enabled {
                                        Image(systemName: "mic.slash").accessibilityLabel("Tap only")
                                    }
                                    Image(systemName: "arrow.up.right").foregroundStyle(.secondary)
                                }.padding().contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            if route.id != routes.last?.id { Divider().padding(.leading, 64) }
                        }
                    }.background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 20))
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
            .navigationTitle("Shortcuts").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Routes") { voice.cancel(); editor = true } }
            .sheet(isPresented: $editor) {
                RouteEditor(items: routes) { updated in
                    if !updated.contains(where: { $0.id == directID }) { directID = Route.dot.id }
                    store(updated)
                }
            }
            .onAppear { importSyncedNames(); consumeAsk() }
            .onChange(of: askAt) { _, _ in consumeAsk() }
            .fullScreenCover(isPresented: $vision) { VisionScreen() }
            .fullScreenCover(isPresented: $preview) { PreviewScreen() }
            .task(id: glasses.ready) { if glasses.ready { await meta.watch() } }
            .onChange(of: meta.update) { _, _ in consumeIntent() }
            .onChange(of: phase) { _, state in
                meta.record("Scene " + String(describing: state))
                if state == .active {
                    if awaitingReturn { meta.record("Returned to Aura"); awaitingReturn = false }
                    meta.reconnect(force: false)
                    consumeAsk()
                    consumeIntent()
                }
                if state == .background { voice.cancel() }
            }
        }
    }
    func consumeIntent() {
        guard !vision, glasses.ready, meta.shouldLaunch(active: phase == .active) else { return }
        if preview {
            glasses.stop()
            preview = false
        }
        editor = false
        if router {
            meta.record("Starting destination selection")
            meta.lastResult = "Voice router selected"
            listen()
        } else {
            if let direct { launch(direct) } else { editor = true }
        }
    }

    private func store(_ updated: [ShortcutRoute]) {
        guard let data = try? JSONEncoder().encode(updated) else { return }
        routes = updated
        UserDefaults.standard.set(data, forKey: ShortcutRoute.storage)
    }
    private func importSyncedNames() {
        let path = URL.cachesDirectory.appending(path: "AuraShortcutNames.txt")
        guard let names = try? String(contentsOf: path, encoding: .utf8) else { return }
        let additions = ShortcutRoute.additions(names, to: routes)
        store(routes + additions)
        Trace.event("Synced route count " + String(routes.count))
        try? FileManager.default.removeItem(at: path)
    }
    private func consumeAsk() {
        guard !vision, askAt > 0, phase == .active else { return }
        let age = Date.now.timeIntervalSince1970 - askAt
        askAt = 0
        guard (0..<12).contains(age), !voice.listening else { return }
        if preview { glasses.stop(); preview = false }
        editor = false
        listen()
    }
    func listen() { Task { await voice.listen(routes, launch: launch) } }
    func launch(_ route: ShortcutRoute) {
        voice.cancel()
        guard let url = Route.url(route.shortcut) else { editor = true; return }
        guard phase == .active else { meta.lastResult = "Unlock your phone and repeat."; return }
        meta.record("Requesting shortcut")
        awaitingReturn = true
        openURL(url) { ok in
            if !ok { awaitingReturn = false }
            meta.lastResult = ok ? "Sent to Shortcuts · " + route.name : "Could not open Shortcuts. Check Routes."
            meta.record(ok ? "iOS accepted URL" : "iOS declined URL")
        }
    }
}
