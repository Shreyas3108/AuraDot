import SwiftUI
import MWDATCore
import MWDATCamera

@MainActor
final class Glasses: ObservableObject {
    @Published var frame: UIImage?
    @Published var status = "Connect your glasses in Meta AI first."
    @Published var ready = false
    @Published var active = false
    @Published private var available = false
    @Published private var requesting = false
    @Published private var registrationRequest: RegistrationRequest?
    @Published private(set) var waitingForMeta = false
    private var lastAnsweredFlow: String?
    var needsDecision: Bool { registrationRequest != nil }
    var canRegister: Bool { available && !requesting && !needsDecision }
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
        Trace.event("App initialized")
        do { try Wearables.configure() }
        catch { Trace.event("Configuration error"); status = "Meta SDK setup failed. Check the bundle and developer settings."; return }
        configured = true
        let sdk = Wearables.shared
        ready = sdk.registrationState == .registered
        Trace.event(ready ? "Registered at startup" : "Waiting for registration")
        #if AURA_LINK_TEST || AURA_REGISTRATION_CHECK
        print("AURA_TEST setup \(sdk.registrationState.rawValue)")
        #endif
    }

    func monitor() async {
        guard configured else { return }
        for await state in Wearables.shared.registrationStateStream() {
            Trace.event("Registration state " + String(state.rawValue))
            let previous = ready
            ready = state == .registered
            available = state == .available
            waitingForMeta = state == .registering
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
        guard configured, canRegister, Wearables.shared.registrationState == .available else { return }
        requesting = true
        #if AURA_REGISTRATION_CHECK
        testOnce = false
        #endif
        defer { requesting = false }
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
        Trace.event("Received app link")
        guard configured,
              let config = Bundle.main.infoDictionary?["MWDAT"] as? [String: Any],
              let link = config["AppLinkURLScheme"] as? String, let expected = URL(string: link),
              MetaCallback.accepts(url, expected: expected, diagnostic: config["MetaAppID"] as? String == "0")
        else { return }
        #if AURA_LINK_TEST || AURA_REGISTRATION_CHECK
        print("AURA_TEST callback received")
        #endif
        do {
            let handled = try await Wearables.shared.handleUrl(url, onRegistrationRequest: { [weak self] request in
                Task { @MainActor in
                    guard let self, request.flowID != self.lastAnsweredFlow,
                          request.flowID != self.registrationRequest?.flowID else { return }
                    // A newer request supersedes a stale prompt. Never auto-approve a link.
                    self.registrationRequest = request
                    #if AURA_LINK_TEST || AURA_REGISTRATION_CHECK
                    print("AURA_TEST connection confirmation needed")
                    #endif
                }
            })
            Trace.event(handled ? "SDK accepted callback" : "SDK ignored callback")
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
    func answerRegistration(allow: Bool) async {
        guard let request = registrationRequest, !requesting else { return }
        requesting = true
        registrationRequest = nil
        lastAnsweredFlow = request.flowID
        defer { requesting = false }
        do {
            if allow {
                status = "Waiting for Meta AI to finish connecting…"
                try await request.continueRegistration()
            } else {
                try await request.cancelRegistration(returnToMetaAI: false)
                status = "Connection request declined."
            }
        } catch {
            switch error {
            case .networkUnavailable: status = "Connect to the internet and request a new connection."
            case .alreadyHandled, .invalidRequest: status = "This request is no longer valid. Start a new one in Meta AI."
            case .metaAINotInstalled: status = "Install or update Meta AI on this iPhone."
            case .configurationInvalid: status = "Check the registered iOS app and callback settings."
            case .cancellationFailed: status = "Could not decline this request. Check its status in Meta AI."
            case .registrationFailed: status = "Could not connect. Check that your Meta AI account accepted the Beta invitation."
            }
        }
    }
    func start() async {
        guard ready, !active else { return }
        active = true
        let run = UUID()
        epoch = run
        Trace.event("Camera permission check")
        lastFrame = Date()
        status = "Checking camera permission…"
        do {
            let sdk = Wearables.shared
            var access = try await sdk.checkPermissionStatus(.camera)
            guard run == epoch else { return }
            if access != .granted {
                Trace.event("Requesting camera permission")
                status = "Approve camera access in Meta AI and return to Aura."
                access = try await sdk.requestPermission(.camera)
            }
            guard run == epoch else { return }
            guard access == .granted else { stop("Camera permission denied in Meta AI."); return }
            Trace.event("Camera permission granted")
            for _ in 0..<100 {
                guard run == epoch else { return }
                if UIApplication.shared.applicationState == .active { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            guard run == epoch else { return }
            guard UIApplication.shared.applicationState == .active else {
                stop("Return to Aura and start the preview again."); return
            }
            let device = AutoDeviceSelector(wearables: sdk)
            selector = device
            let link = try sdk.createSession(deviceSelector: device)
            session = link
            link.statePublisher.listen { [weak self] state in
                Task { @MainActor in
                    guard let self, self.epoch == run else { return }
                    Trace.event("Camera session " + String(describing: state))
                    if state == .started { self.attach(run) }
                    if state == .paused { self.status = "Session paused. Put on the glasses and end any other camera session." }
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
            if link.state == .started { attach(run) }
        } catch { if epoch == run { stop("Could not start. \(error)") } }
    }
    private func attach(_ run: UUID) {
        guard let session, camera == nil else { return }
        do {
            Trace.event("Attaching camera")
            let config = StreamConfiguration()
            guard let lens = try session.addCamera(config: config) else {
                stop("Camera unavailable. End other camera sessions and retry."); return
            }
            camera = lens
            lens.stream.statePublisher.listen { [weak self] state in
                Task { @MainActor in
                    guard let self, self.epoch == run else { return }
                    Trace.event("Camera stream " + String(describing: state))
                    switch state {
                    case .waitingForDevice: self.status = "Waiting for glasses. Wear them and check Bluetooth."
                    case .streaming: self.status = "Receiving video. Waiting for a picture…"
                    case .paused: self.status = "Camera paused. Check that the glasses are on."
                    default: break
                    }
                }
            }.store(in: listeners)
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
                    switch error {
                    case .localNetworkPermissionDenied:
                        Trace.event("Local network denied")
                        self?.stop("Allow Local Network for Aura Dot in iPhone Settings, then retry.")
                    case .permissionDenied:
                        Trace.event("Camera access denied")
                        self?.stop("Allow camera access for Aura Dot in Meta AI.")
                    case .hingesClosed: self?.stop("Unfold and wear the glasses.")
                    default:
                        Trace.event("Camera stream error")
                        self?.stop("Stream error. \(error)")
                    }
                }
            }.store(in: listeners)
            status = "Waiting for camera frames…"
            lens.stream.start()
        } catch { stop("Camera unavailable. \(error)") }
    }
    func checkFreshness() {
        guard active else { return }
        if session == nil {
            if Date().timeIntervalSince(lastFrame) > 60 { stop("Permission check timed out. Check Meta AI and retry.") }
            return
        }
        let gap = Date().timeIntervalSince(lastFrame)
        if gap > 2 && frame != nil { frame = nil; status = "Feed paused. Waiting for frames…" }
        if gap > 25 { stop("No frames. Wake the glasses and try again.") }
    }
    func stop(_ message: String = "Preview stopped.") {
        Trace.event("Camera stopped")
        epoch = UUID()
        listeners.clear()
        camera?.stream.stop()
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
