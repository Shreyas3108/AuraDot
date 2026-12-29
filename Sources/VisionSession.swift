import SwiftUI
import AVFoundation

@MainActor @Observable
final class VisionSession {
    private(set) var active = false
    private(set) var local = false
    private(set) var status = "Wear your glasses. Start here with the phone unlocked."
    private(set) var route = ""
    private(set) var frames = 0
    private(set) var sent = 0
    private(set) var replies = 0
    private(set) var backgroundFrames = 0
    private(set) var backgroundSent = 0
    private(set) var backgroundReplies = 0
    private(set) var microphone = false
    private(set) var seconds = 0
    private var run = UUID()
    private weak var glasses: Glasses?
    private var audio: VisionAudio?
    private var socket: LiveSocket?
    private var monitor: Task<Void, Never>?
    private var lastPicture = ContinuousClock.now
    private var lastMic = ContinuousClock.now
    private var started = ContinuousClock.now
    private var lastReply: ContinuousClock.Instant?
    private var connecting = ContinuousClock.now
    private var lastSent: ContinuousClock.Instant?
    private let speech = AVSpeechSynthesizer()
    private var background: Bool { UIApplication.shared.applicationState == .background }

    func start(_ camera: Glasses, localOnly: Bool) async {
        guard !active, !camera.active, camera.ready, !background else { return }
        let key = localOnly ? nil : VisionKey.read()
        guard localOnly || key != nil else { status = "Unlock and save a Gemini key first."; return }
        speech.stopSpeaking(at: .immediate)
        let token = UUID()
        run = token
        active = true
        local = localOnly
        glasses = camera
        seconds = 0
        frames = 0
        sent = 0
        replies = 0
        lastSent = nil
        lastReply = nil
        backgroundFrames = 0
        backgroundSent = 0
        backgroundReplies = 0
        microphone = false
        route = ""
        status = "Checking Bluetooth audio…"
        let allowed = await AVAudioApplication.requestRecordPermission()
        guard run == token else { return }
        guard allowed else { stop("Allow microphone access in Settings."); return }
        let audio = VisionAudio()
        self.audio = audio
        do {
            try audio.prepare()
            for _ in 0..<20 {
                try await Task.sleep(for: .milliseconds(150))
                guard run == token else { return }
                if audio.routed { break }
            }
            try audio.start { [weak self] pcm in
                let captured = ContinuousClock.now
                Task { @MainActor in
                    guard let self, self.run == token, self.audio?.routed == true,
                          captured.duration(to: .now) < .seconds(1) else { return }
                    self.lastMic = .now
                    if !self.microphone { self.microphone = true }
                    if self.lastSent != nil && self.lastPicture.duration(to: .now) < .seconds(3) {
                        self.socket?.send(pcm, video: false)
                    }
                }
            } interrupted: { [weak self] in
                if self?.run == token { self?.stop("Audio interrupted. Start again when ready.") }
            }
        } catch VisionAudio.Failure.headset {
            stop("Select your glasses as the Bluetooth call headset and try again."); return
        } catch {
            stop("Could not start audio. End other calls and retry."); return
        }
        route = audio.name
        status = "Waiting for the glasses camera…"
        let decoder = VisionFrames { [weak self] result in
            let captured = ContinuousClock.now
            Task { @MainActor in
                guard let self, self.run == token, captured.duration(to: .now) < .seconds(1) else { return }
                switch result {
                case .success(let jpeg): self.picture(jpeg)
                case .failure(let failure): self.stop("Video decoding stopped (\(failure.status)).")
                }
            }
        }
        await camera.start(vision: decoder)
        guard run == token else { return }
        guard camera.active else { stop(camera.status); return }
        started = .now
        lastMic = .now
        lastPicture = .now
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, self.run == token else { return }
                self.check()
            }
        }
        // Wait for glasses Wi-Fi to settle before opening Google's connection.
        if let key {
            while run == token && frames == 0 { try? await Task.sleep(for: .milliseconds(200)) }
            guard run == token else { return }
            let socket = LiveSocket(key: key)
            self.socket = socket
            socket.onEvent = { [weak self] event in
                guard let self, self.run == token else { return }
                switch event {
                case .ready: self.status = "Connected. Sending a fresh frame…"
                case .audio(let pcm):
                    if self.lastReply.map({ $0.duration(to: .now) > .seconds(1) }) ?? true {
                        self.replies += 1
                        if self.background { self.backgroundReplies += 1 }
                        Trace.event(self.background ? "Vision reply background" : "Vision reply foreground")
                    }
                    self.lastReply = .now
                    self.audio?.play(pcm)
                case .interrupt: self.audio?.flush()
                case .drain:
                    self.connecting = .now
                    self.lastSent = nil
                    self.status = "Reconnecting to Gemini…"
                case .error(let reason): self.stop(reason)
                case .ended: self.stop("Gemini ended the conversation.")
                case .ignore: break
                }
            }
            socket.onSent = { [weak self] video in
                guard let self, self.run == token, video else { return }
                self.sent += 1
                if self.background { self.backgroundSent += 1 }
                if self.lastSent == nil {
                    self.status = "Live with Gemini. Ask a question, then try locking your phone."
                    Trace.event("Vision first frame sent")
                    UIAccessibility.post(notification: .announcement, argument: self.status)
                }
                self.lastSent = .now
            }
            connecting = .now
            status = "Connecting to Gemini Live…"
            socket.connect()
        }
    }

    private func picture(_ jpeg: Data) {
        lastPicture = .now
        frames += 1
        if background { backgroundFrames += 1 }
        if frames == 1 {
            Trace.event("Vision first JPEG")
            if local { status = "Local test running. Lock for 20 seconds, then check the background count." }
        }
        if socket?.ready == true { socket?.send(jpeg, video: true) }
    }

    private func check() {
        guard let glasses, glasses.active else { stop(glasses?.status ?? "Camera stopped."); return }
        guard audio?.running == true, lastMic.duration(to: .now) < .seconds(4) else {
            stop("Bluetooth audio stopped. Check your glasses."); return
        }
        guard lastPicture.duration(to: .now) < .seconds(frames == 0 ? 30 : 5) else {
            stop("No fresh glasses picture. Vision stopped."); return
        }
        if let socket, !socket.ready, connecting.duration(to: .now) > .seconds(18) {
            stop("Gemini timed out. Check cellular data while on glasses Wi-Fi."); return
        }
        if let lastSent, lastSent.duration(to: .now) > .seconds(6) {
            stop("Frame uploads stalled. Check mobile data."); return
        }
        let elapsed = Int(started.duration(to: .now).components.seconds)
        guard elapsed < (local ? 90 : 1800) else { stop("Test complete. Vision stopped."); return }
        if seconds != elapsed, elapsed.isMultiple(of: 10) { report() }
        seconds = elapsed
    }

    private func report() {
        Trace.event("Vision \(frames) decoded \(sent) sent \(replies) audio bursts, background \(backgroundFrames)/\(backgroundSent)/\(backgroundReplies)")
    }

    func stop(_ message: String = "Vision stopped.") {
        guard active else { return }
        run = UUID()
        monitor?.cancel()
        monitor = nil
        socket?.close()
        socket = nil
        let announce = background && audio?.routed == true
        audio?.stop()
        audio = nil
        if glasses?.active == true { glasses?.stop() }
        active = false
        status = message
        report()
        Trace.event("Vision stopped")
        if announce { speech.speak(AVSpeechUtterance(string: "Aura Vision stopped.")) }
    }
}
