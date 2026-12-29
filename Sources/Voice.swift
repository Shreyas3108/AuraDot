import Speech
import AVFoundation
import SwiftUI

@MainActor
final class Voice: ObservableObject {
    @Published var listening = false
    @Published var note = ""
    private var engine: AVAudioEngine?
    private let speaker = AVSpeechSynthesizer()
    private var task: SFSpeechRecognitionTask?
    private var token = UUID()
    private var installed = false
    private var ownsAudio = false
    private var transcript = ""
    private var timeout: Task<Void, Never>?
    func listen(_ choices: [ShortcutRoute], launch: @escaping (ShortcutRoute) -> Void) async {
        cancel()
        let id = token
        let routes = choices.filter(\.enabled)
        guard !routes.isEmpty else { note = "Enable a voice route first."; return }
        listening = true
        note = "Checking permissions…"
        let auth = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard token == id else { return }
        let allowed = auth == .authorized ? await AVAudioApplication.requestRecordPermission() : false
        guard token == id else { return }
        guard allowed else {
            cancel(); note = "Allow microphone and speech recognition in Settings."; return
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-IN")), recognizer.isAvailable else {
            cancel(); note = "English speech unavailable. Tap a shortcut."; return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP])
            try session.setActive(true)
            ownsAudio = true
            let headsets = (session.availableInputs ?? []).filter { $0.portType == .bluetoothHFP }
            if headsets.count == 1 { try? session.setPreferredInput(headsets[0]) }
            try? await Task.sleep(for: .milliseconds(300))
            guard token == id else { return }
            note = "Which shortcut?"
            Trace.event("Speaking prompt")
            speaker.usesApplicationAudioSession = true
            let prompt = AVSpeechUtterance(string: "Which shortcut?")
            prompt.voice = AVSpeechSynthesisVoice(language: "en-IN")
            speaker.speak(prompt)
            try? await Task.sleep(for: .milliseconds(300))
            for _ in 0..<100 {
                guard token == id else { return }
                if !speaker.isSpeaking { break }
                try? await Task.sleep(for: .milliseconds(50))
            }
            guard token == id else { return }
            if speaker.isSpeaking { speaker.stopSpeaking(at: .immediate) }
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
            if recognizer.supportsOnDeviceRecognition {
                request.contextualStrings = Array(routes.flatMap(\.phrases).prefix(100))
            }
            request.shouldReportPartialResults = true
            let engine = AVAudioEngine()
            self.engine = engine
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                cancel(); note = "No microphone available."; return
            }
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
            installed = true
            try engine.start()
            Trace.event(session.currentRoute.inputs.contains { $0.portType == .bluetoothHFP } ? "Bluetooth microphone" : "Other microphone")
            note = "Listening…"
            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let words = result?.bestTranscription.formattedString
                let done = result?.isFinal == true
                let failed = error != nil
                Task { @MainActor in
                    guard let self, self.token == id else { return }
                    if let words { self.transcript = words; self.note = words }
                    if done { self.finish(routes, launch) }
                    else if failed { self.cancel(); self.note = "Speech stopped. Try again." }
                }
            }
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                guard let self, self.token == id, !Task.isCancelled else { return }
                request.endAudio()
                try? await Task.sleep(for: .milliseconds(650))
                if self.token == id { self.finish(routes, launch) }
            }
        } catch {
            cancel()
            Trace.event("Audio unavailable")
            note = "Microphone busy. End other calls and retry."
        }
    }
    private func finish(_ entries: [ShortcutRoute], _ launch: (ShortcutRoute) -> Void) {
        let route = ShortcutRoute.match(transcript, in: entries)
        cancel()
        if let route { launch(route) }
        else { note = "No single match. Say one of your saved names." }
    }
    func cancel() {
        token = UUID()
        timeout?.cancel()
        timeout = nil
        if speaker.isSpeaking { speaker.stopSpeaking(at: .immediate) }
        task?.cancel()
        task = nil
        engine?.stop()
        if installed { engine?.inputNode.removeTap(onBus: 0); installed = false }
        engine = nil
        if ownsAudio {
            let session = AVAudioSession.sharedInstance()
            try? session.setPreferredInput(nil)
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            ownsAudio = false
        }
        transcript = ""
        listening = false
        note = ""
    }
}
