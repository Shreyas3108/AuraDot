import SwiftUI
import Network

// NWPathMonitor describes the default path, not the camera's private connection.
// Cellular policy is also enforced on the actual Google network session.
@MainActor
final class VisionNetwork: ObservableObject {
    @Published private(set) var path = "Checking…"
    private var monitor: NWPathMonitor?

    func start() {
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        self.monitor = monitor
        monitor.pathUpdateHandler = { [weak self, weak monitor] path in
            let label: String
            if path.status != .satisfied { label = "Offline" }
            else if path.usesInterfaceType(.cellular) { label = "Cellular" }
            else if path.usesInterfaceType(.wifi) { label = "Wi-Fi" }
            else { label = "Other" }
            Task { @MainActor in
                guard let self, let monitor, self.monitor === monitor, self.path != label else { return }
                self.path = label
                Trace.event("Vision default network " + label)
            }
        }
        monitor.start(queue: DispatchQueue(label: "Aura.Internet"))
    }

    func stop() {
        monitor?.cancel()
        monitor = nil
    }
}

struct VisionNetworkStatus: View {
    @ObservedObject var pairing: AwarePairing
    @StateObject private var network = VisionNetwork()
    let active: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Internet route", value: network.path).font(.headline)
            if active { Text(pairing.message) }
            else { Text("Start on your usual Wi-Fi. On first use, pair with the code shown in Aura.") }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.mint.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
        .onAppear { network.start() }
        .onDisappear { network.stop() }
    }
}
