import SwiftUI

struct PreviewScreen: View {
    @EnvironmentObject var glasses: Glasses
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) var phase
    @State private var test = false
    @State private var zoom = false
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if test {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    VStack(spacing: 26) {
                        Text("TEST CARD").font(.headline)
                        Image(systemName: "bicycle").font(.system(size: 88)).foregroundStyle(.mint)
                        Text("Chennai").font(.largeTitle.bold())
                        Text(context.date, format: .dateTime.hour().minute().second()).monospacedDigit()
                    }
                }
            } else if let frame = glasses.frame {
                GeometryReader { proxy in
                    Image(uiImage: frame).resizable().scaledToFit()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .scaleEffect(zoom ? 2 : 1).clipped()
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Glasses camera").font(.largeTitle.bold())
                        Text(glasses.status).foregroundStyle(.mint)
                        if !glasses.active {
                            Button(glasses.ready ? "Start local preview" : "Connect with Meta AI") {
                                Task { if glasses.ready { await glasses.start() } else { await glasses.register() } }
                            }.buttonStyle(.borderedProminent).foregroundStyle(.black)
                                .disabled(!glasses.ready && !glasses.canRegister)
                            Button("Show test card") { test = true }
                            Divider()
                            Text("Share with Gemini Live").font(.headline)
                            Text("1. Register and approve the camera before sharing. Stop the local preview.")
                            Text("2. Silence notifications. In Gemini Live, start screen sharing. Return here and start the preview or test card.")
                            Text("3. Ask what’s visible. End sharing in Gemini or iOS before leaving this view.")
                            Text("The entire screen is shared. Stopping the camera does not stop screen sharing. Use only while stationary and with permission.")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else { ProgressView() }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(24)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                if test { Button("End test") { test = false } }
                else if glasses.active {
                    Button("Stop camera", role: .destructive) { glasses.stop(); zoom = false }
                    if glasses.frame != nil {
                        Spacer()
                        Button(zoom ? "1×" : "2×") { zoom.toggle() }
                    }
                } else { Button("Close") { dismiss() } }
            }.buttonStyle(.bordered).padding().background(.black.opacity(0.8))
        }
        .overlay { AwarePairingPanel(pairing: glasses.pairing) }
        .onChange(of: phase) { _, state in
            if state == .background && glasses.hasSession { glasses.stop("Preview ended in background.") }
        }
        .onDisappear { if glasses.active { glasses.stop() } }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                glasses.checkFreshness()
            }
        }
    }
}
