import SwiftUI
import MWDATCore
import MWDATCamera

@MainActor
final class Glasses: ObservableObject {
    @Published var frame: UIImage?
    @Published var status = "Connect your glasses in Meta AI first."
    @Published var ready = false
    @Published var active = false
    @Published private(set) var canRegister = false
    private var requesting = false
    private var configured = false
    #if AURA_REGISTRATION_CHECK
    private var testOnce = ProcessInfo.processInfo.arguments.contains("-AuraCheckRegistration")
    #endif
    private var session: DeviceSession?
    private var camera: MWDATCamera.Camera?
    private var selector: AutoDeviceSelector?
    private let listeners = ListenerTokenBag()
    private var epoch = UUID()
    private var lastFrame = Date.distantPast

    init() {
        do { try Wearables.configure() }
        catch { status = "Meta SDK setup failed. Check the bundle and developer settings."; return }
        configured = true
        let sdk = Wearables.shared
        ready = sdk.registrationState == .registered
        #if AURA_LINK_TEST || AURA_REGISTRATION_CHECK
        print("AURA_TEST setup \(sdk.registrationState.rawValue)")
        #endif
    }

    func monitor() async {
        guard configured else { return }
        for await state in Wearables.shared.registrationStateStream() {
            let previous = ready
            ready = state == .registered
            canRegister = state == .available && !requesting
            if !ready && active { stop("Registration ended.") }
            switch state {
            case .available: status = previous ? "Connection ended." : "Ready to connect to Meta AI."
            case .registering: status = "Waiting for Meta AI to finish connecting…"
            case .registered: status = "Registered. Start preview when ready."
            case .unavailable: status = "Waiting for the Meta SDK…"
            }
            #if AURA_LINK_TEST || AURA_REGISTRATION_CHECK
            print("AURA_TEST registration \(state.rawValue)")
            #endif
            #if AURA_REGISTRATION_CHECK
            if state == .available && testOnce {
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(1))
                    guard let self, self.testOnce, UIApplication.shared.applicationState == .active else { return }
                    await self.register()
                }
            }
            #endif
        }
    }
    func register() async {
        guard configured, canRegister, !requesting, Wearables.shared.registrationState == .available else { return }
        requesting = true
        canRegister = false
        #if AURA_REGISTRATION_CHECK
        testOnce = false
        #endif
        defer {
            requesting = false
            canRegister = Wearables.shared.registrationState == .available
        }
        #if AURA_LINK_TEST || AURA_REGISTRATION_CHECK
        print("AURA_TEST registration requested")
        #endif
        do {
            try await Wearables.shared.startRegistration()
            #if AURA_LINK_TEST || AURA_REGISTRATION_CHECK
            print("AURA_TEST startRegistration returned")
            #endif
        }
        catch {
            #if AURA_LINK_TEST || AURA_REGISTRATION_CHECK
            print("AURA_TEST error \(error.rawValue)")
            #endif
            switch error {
            case .alreadyRegistered:
                ready = Wearables.shared.registrationState == .registered
                status = "Already registered with Meta AI."
            case .unauthorized:
                status = "Meta did not authorize this app. Check your account and the Developer Mode setting in Meta AI."
            case .configurationInvalid:
                status = "Check the registered iOS app and callback settings."
            case .metaAINotInstalled:
                status = "Install or update Meta AI on this iPhone."
            case .networkUnavailable:
                status = "Connect your iPhone to the internet and retry."
            default:
                status = "Registration failed (\(error.rawValue)). Open Meta AI, verify the glasses connection and try again."
            }
        }
    }
    func callback(_ url: URL) async {
        #if AURA_LINK_TEST || AURA_REGISTRATION_CHECK
        print("AURA_TEST incoming callback before validation")
        #endif
        guard configured,
              let config = Bundle.main.infoDictionary?["MWDAT"] as? [String: Any],
              let link = config["AppLinkURLScheme"] as? String, let expected = URL(string: link),
              url.scheme == expected.scheme else { return }
        if expected.scheme == "https" {
            guard url.host == expected.host, url.port == expected.port,
                  url.path == expected.path || url.path.hasPrefix(expected.path + "/") else { return }
        } else {
            guard config["MetaAppID"] as? String == "0", expected.scheme == "auraraylocal" else { return }
        }
        #if AURA_LINK_TEST || AURA_REGISTRATION_CHECK
        print("AURA_TEST callback received")
        #endif
        do {
            let handled = try await Wearables.shared.handleUrl(url)
            #if AURA_LINK_TEST || AURA_REGISTRATION_CHECK
            print("AURA_TEST callback handled \(handled)")
            #endif
        } catch {
            #if AURA_LINK_TEST || AURA_REGISTRATION_CHECK
            print("AURA_TEST callback error \(error.rawValue)")
            #endif
            status = "Meta AI could not complete the connection (\(error.rawValue)). Check the account in Meta AI."
        }
    }
    func start() async {
        guard ready, !active else { return }
        active = true
        let run = UUID()
        epoch = run
        status = "Checking camera permission…"
        do {
            let sdk = Wearables.shared
            var access = try await sdk.checkPermissionStatus(.camera)
            if access != .granted { access = try await sdk.requestPermission(.camera) }
            guard run == epoch else { return }
            guard access == .granted else { stop("Camera permission denied in Meta AI."); return }
            let device = AutoDeviceSelector(wearables: sdk)
            selector = device
            let link = try sdk.createSession(deviceSelector: device)
            session = link
            link.statePublisher.listen { [weak self] state in
                Task { @MainActor in
                    guard let self, self.epoch == run else { return }
                    if state == .started { self.attach(run) }
                    if state == .stopped { self.stop("Disconnected. Check the glasses and retry.") }
                }
            }.store(in: listeners)
            link.errorPublisher.listen { [weak self] error in
                Task { @MainActor in
                    guard self?.epoch == run else { return }
                    self?.stop("Glasses connection failed. \(error)")
                }
            }.store(in: listeners)
            status = "Waiting for glasses…"
            lastFrame = Date()
            try link.start()
        } catch { if epoch == run { stop("Could not start. \(error)") } }
    }
    private func attach(_ run: UUID) {
        guard let session, camera == nil else { return }
        do {
            let config = StreamConfiguration(videoCodec: .raw, resolution: .medium, frameRate: 15)
            guard let lens = try session.addCamera(config: config) else {
                stop("Camera unavailable. End other camera sessions and retry."); return
            }
            camera = lens
            lens.stream.videoFramePublisher.listen { [weak self] video in
                guard let image = video.makeUIImage() else { return }
                Task { @MainActor in
                    guard self?.epoch == run else { return }
                    self?.frame = image
                    self?.lastFrame = Date()
                }
            }.store(in: listeners)
            lens.stream.errorPublisher.listen { [weak self] error in
                Task { @MainActor in
                    guard self?.epoch == run else { return }
                    self?.stop("Stream error. \(error)")
                }
            }.store(in: listeners)
            status = "Waiting for camera frames…"
            lens.stream.start()
        } catch { stop("Camera unavailable. \(error)") }
    }
    func checkFreshness() {
        guard session != nil else { return }
        let gap = Date().timeIntervalSince(lastFrame)
        if gap > 2 && frame != nil { frame = nil; status = "Feed paused. Waiting for frames…" }
        if gap > 25 { stop("No frames. Wake the glasses and try again.") }
    }
    func stop(_ message: String = "Preview stopped.") {
        epoch = UUID()
        listeners.clear()
        session?.stop()
        camera = nil
        session = nil
        selector = nil
        frame = nil
        active = false
        status = message
    }
    var hasSession: Bool { session != nil }
}
