import SwiftUI
import MWDATCore

// The SDK selects the transport. A successful pairing is separate from a working
// stream and from the iPhone's default internet route.
@MainActor
final class AwarePairing: ObservableObject {
    @Published private(set) var code: String?
    @Published private(set) var message = "Wi-Fi Aware will be requested if available."
    private var request: WiFiAwarePairingHandle?
    private var pendingDevice: DeviceIdentifier?
    private var accepting = false
    private var deadline: Task<Void, Never>?

    var pending: Bool { pendingDevice != nil }

    func begin() {
        accepting = true
        if #available(iOS 26.5, *), Bundle.main.object(forInfoDictionaryKey: "WiFiAwareServices") != nil {
            message = "Wi-Fi Aware enabled. Watch for a pairing request."
        } else { message = "Using the glasses hotspot on this configuration." }
    }

    func observe() async {
        guard #available(iOS 26.5, *), Bundle.main.object(forInfoDictionaryKey: "WiFiAwareServices") != nil else { return }
        Trace.event("Wi-Fi Aware listener ready")
        for await update in Wearables.shared.wiFiAwarePairingUpdates {
            guard !Task.isCancelled else { return }
            switch update {
            case .awaitingConfirmation(let handle):
                guard accepting else { handle.cancel(); continue }
                guard !pending else { continue }
                pendingDevice = handle.deviceIdentifier
                request = handle
                code = handle.pairingCode
                message = "Check the Wi-Fi Aware code before pairing."
                Trace.event("Wi-Fi Aware code requested")
                deadline = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(58)) } catch { return }
                    guard let self, self.request != nil else { return }
                    self.answer(pair: false)
                }
            case .finished(let result):
                guard accepting else { continue }
                switch result {
                case .succeeded(let id):
                    guard pendingDevice == nil || id == pendingDevice else { continue }
                    message = "Wi-Fi Aware paired."
                    Trace.event("Wi-Fi Aware pairing succeeded")
                case .failed(let id), .cancelled(let id):
                    guard pendingDevice == nil || id == pendingDevice else { continue }
                    message = "Wi-Fi Aware did not pair. Meta may offer the glasses hotspot."
                    Trace.event("Wi-Fi Aware pairing failed or cancelled")
                @unknown default:
                    message = "Wi-Fi Aware pairing status unavailable."
                    Trace.event("Wi-Fi Aware unknown result")
                }
                clear()
            @unknown default: continue
            }
        }
    }

    func answer(pair: Bool) {
        guard let handle = request else { return }
        deadline?.cancel()
        code = nil
        request = nil
        if pair {
            message = "Finish pairing in the iPhone prompt."
            Trace.event("Wi-Fi Aware confirmation")
            handle.confirm()
        } else {
            message = "Wi-Fi Aware skipped. Meta may offer the glasses hotspot."
            Trace.event("Wi-Fi Aware skipped")
            handle.cancel()
            clear()
        }
    }

    func end() {
        accepting = false
        request?.cancel()
        clear()
    }

    private func clear() {
        deadline?.cancel()
        deadline = nil
        pendingDevice = nil
        code = nil
        request = nil
    }
}

struct AwarePairingPanel: View {
    @ObservedObject var pairing: AwarePairing
    @Environment(\.scenePhase) private var phase

    var body: some View {
        if let code = pairing.code {
            ZStack {
                Color.black.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Label("Pair with Wi-Fi Aware", systemImage: "wifi").font(.title.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text("Keep your iPhone unlocked. Only continue for your own glasses. Remember this code for the system pairing prompt.")
                        if phase == .active {
                            Text(code).font(.largeTitle.bold().monospacedDigit()).foregroundStyle(.mint)
                                .privacySensitive().accessibilityLabel(code.map(String.init).joined(separator: " "))
                        }
                        Button("Pair glasses") { pairing.answer(pair: true) }
                            .buttonStyle(.borderedProminent).foregroundStyle(.black).controlSize(.large)
                        Button("Use glasses hotspot") { pairing.answer(pair: false) }
                            .buttonStyle(.bordered).controlSize(.large)
                        Text("Meta switches to the hotspot if you skip pairing or wait 60 seconds. This may disconnect home Wi-Fi.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }.padding(24)
                }
            }.accessibilityAddTraits(.isModal)
        }
    }
}
