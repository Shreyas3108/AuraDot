import SwiftUI
import MWDATCore

@MainActor
final class MetaLaunch: ObservableObject {
    @Published var state = "Waiting for registration"
    @Published var lastResult = ""
    @Published private(set) var events: [String] = []
    @Published private(set) var update = 0
    private var gate = LaunchGate()
    private var stream: VoiceInvocationsStream?
    private var linkToken: (any AnyListenerToken)?
    private var eventToken: (any AnyListenerToken)?
    private var errorToken: (any AnyListenerToken)?
    private var current: DeviceIdentifier?
    private var retry: Task<Void, Never>?
    private var watchID = UUID()
    private var streamID = UUID()

    // Ephemeral, fixed descriptions only. Never log a URL, transcript or device ID.
    func record(_ message: String) {
        let stamp = Date.now.formatted(.dateTime.hour().minute().second())
        Trace.event(message)
        events.insert("\(stamp)  \(message)", at: 0)
        if events.count > 25 { events.removeLast() }
    }

    func watch() async {
        let run = UUID()
        watchID = run
        reset()
        defer { if watchID == run { reset() } }
        let sdk = Wearables.shared
        let updates = sdk.devicesStream()
        select(sdk.devices)
        for await ids in updates {
            guard !Task.isCancelled, watchID == run else { break }
            select(ids)
        }
    }

    private func select(_ ids: [DeviceIdentifier]) {
        Trace.event("Available glasses " + String(ids.count))
        if let current, ids.contains(current) { connect(current, force: false); return }
        reset()
        guard let id = ids.first, let device = Wearables.shared.deviceForIdentifier(id) else { return }
        current = id
        linkToken = device.addLinkStateListener { [weak self] _ in
            Task { @MainActor in self?.connect(id, force: false) }
        }
        connect(id)
    }

    private func stopStream() {
        streamID = UUID()
        retry?.cancel()
        stream?.stop()
        stream = nil
        eventToken = nil
        errorToken = nil
    }

    private func reset() {
        stopStream()
        current = nil
        linkToken = nil
        state = "Waiting for glasses"
    }

    func reconnect(force: Bool = true) {
        if let current { connect(current, force: force) }
    }

    private func connect(_ id: DeviceIdentifier, force: Bool = false) {
        guard id == current else { return }
        guard Wearables.shared.deviceForIdentifier(id)?.linkState == .connected else {
            stopStream()
            state = "Glasses disconnected"
            record(state)
            return
        }
        guard force || stream == nil else { return }
        stopStream()
        let run = streamID
        record("Glasses connected")
        do {
            let source = try VoiceInvocationsStream(wearables: Wearables.shared)
            stream = source
            eventToken = source.invocationsPublisher.listen { [weak self] action in
                guard let launch = action as? LaunchApp else { return }
                let when = ContinuousClock.now
                Task { @MainActor in
                    Trace.event("Launch callback")
                    guard let self, self.streamID == run, self.current == launch.deviceIdentifier else {
                        _ = await launch.responseHandle.sendFailure(actionOutput: nil)
                        return
                    }
                    self.record("LaunchApp received")
                    let accepted = self.gate.receive(at: when)
                    // Complete the SDK response before iOS can suspend us for Shortcuts.
                    let sent = await launch.responseHandle.sendSuccess(actionOutput: nil)
                    self.record(sent ? "Acknowledgement sent" : "Acknowledgement failed")
                    guard accepted else { self.record("Repeat suppressed"); return }
                    self.gate.finishAcknowledgement(for: when)
                    self.update += 1
                }
            }
            errorToken = source.errorPublisher.listen { [weak self] error in
                Task { @MainActor in
                    guard self?.streamID == run else { return }
                    self?.failed(error.description)
                }
            }
            try source.start(deviceIdentifier: id)
            #if AURA_LINK_TEST
            state = "Glasses connected. Voice listener started for diagnostics."
            #else
            state = "Listening for Meta launch"
            #endif
            record(state)
        } catch { failed(String(describing: error)) }
    }

    func shouldLaunch(active: Bool) -> Bool {
        switch gate.consume(active: active, at: .now) {
        case .launch: return true
        case .expired:
            record("Launch expired")
            lastResult = "Launch expired. Please repeat."
        case .waiting:
            record("Waiting for foreground or acknowledgement")
            lastResult = "Launch received. Bring Aura to the foreground."
        case .idle: break
        }
        return false
    }

    private func failed(_ cause: String) {
        stopStream()
        state = "Voice link: " + cause
        record("Voice link failed. Retrying.")
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.reconnect()
        }
    }
}
