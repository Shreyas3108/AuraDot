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
    private(set) var caption = ""
    private(set) var volume = 0
    private(set) var micPeak = 0
    private(set) var replyPeak = 0
    private(set) var receivedBytes = 0
    private(set) var playedBytes = 0
    private(set) var micBytes = 0
    private var ignoreMicUntil = ContinuousClock.now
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

    func start(_ camera: Glasses, localOnly: Bool, allowCellular: Bool = false) async {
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
        micBytes = 0
        replyPeak = 0
        receivedBytes = 0
        playedBytes = 0
        micPeak = 0
        caption = ""
        ignoreMicUntil = .now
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
                    self.micPeak = max(self.micPeak, LiveProtocol.peak(pcm))
                    if self.lastSent != nil && self.lastPicture.duration(to: .now) < .seconds(3) {
                        // Suppress echo during playback. Silence keeps automatic voice detection timed.
                        let quiet = self.audio?.pending != 0 || ContinuousClock.now < self.ignoreMicUntil
                        self.socket?.send(quiet ? Data(count: pcm.count) : pcm, video: false)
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
        volume = audio.volume
        audio.chime()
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
            Trace.event(allowCellular ? "Vision Gemini cellular allowed" : "Vision Gemini cellular blocked")
            let socket = LiveSocket(key: key, allowCellular: allowCellular)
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
                    self.receivedBytes += pcm.count
                    self.replyPeak = max(self.replyPeak, LiveProtocol.peak(pcm))
                    let size = pcm.count
                    self.audio?.play(pcm) { [weak self] in
                        guard let self, self.run == token else { return }
                        self.playedBytes += size
                        self.ignoreMicUntil = .now.advanced(by: .milliseconds(220))
                    }
                case .caption(let text):
                    self.caption = String((self.caption + text).suffix(450))
                case .interrupt:
                    Trace.event("Vision interrupted by voice")
                    self.audio?.flush()
                    self.ignoreMicUntil = .now
                case .drain:
                    self.connecting = .now
                    self.lastSent = nil
                    self.status = "Reconnecting to Gemini…"
                case .error(let reason): self.stop(reason)
                case .ended: self.stop("Gemini ended the conversation.")
                case .ignore: break
                }
            }
            socket.onSent = { [weak self] video, bytes in
                guard let self, self.run == token else { return }
                if !video { self.micBytes += bytes; return }
                self.sent += 1
                if self.background { self.backgroundSent += 1 }
                if self.lastSent == nil {
                    self.status = "Live. Wait for the first description, then ask your question."
                    if self.sent == 1 { self.describe() }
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

    func describe() {
        guard active, socket?.ready == true, lastPicture.duration(to: .now) < .seconds(3) else { return }
        caption = ""
        ignoreMicUntil = .now.advanced(by: .seconds(4))
        socket?.describe()
        Trace.event("Vision requested description")
    }

    func testAudio() {
        guard active else { return }
        audio?.chime()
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
        if frames == 0 && glasses.pairing.pending {
            guard started.duration(to: .now) < .seconds(105) else {
                stop("Pairing timed out. Retry with your iPhone unlocked."); return
            }
            lastPicture = .now
            return
        }
        guard lastPicture.duration(to: .now) < .seconds(frames == 0 ? 30 : 5) else {
            stop("No fresh glasses picture. Vision stopped."); return
        }
        if let socket, !socket.ready, connecting.duration(to: .now) > .seconds(18) {
            stop("Gemini timed out. Check the internet route and your cellular setting."); return
        }
        if let lastSent, lastSent.duration(to: .now) > .seconds(6) {
            stop("Frame uploads stalled. Check your internet connection."); return
        }
        volume = audio?.volume ?? 0
        let elapsed = Int(started.duration(to: .now).components.seconds)
        guard elapsed < (local ? 90 : 1800) else { stop("Test complete. Vision stopped."); return }
        if seconds != elapsed, elapsed.isMultiple(of: 10) { report() }
        seconds = elapsed
    }

    private func report() {
        Trace.event("Vision audio volume \(volume) mic peak \(micPeak) sent ms \(micBytes / 32) reply peak \(replyPeak) received ms \(receivedBytes / 48) played ms \(playedBytes / 48)")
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
        caption = ""
        status = message
        report()
        Trace.event("Vision stopped")
        if announce { speech.speak(AVSpeechUtterance(string: "Aura Vision stopped.")) }
    }
}
