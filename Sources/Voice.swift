import Speech
import AVFoundation
import SwiftUI

@MainActor
final class Voice: ObservableObject {
    @Published var listening = false
    @Published var note = ""
    private let engine = AVAudioEngine()
    private var task: SFSpeechRecognitionTask?
    private var token = UUID()
    private var installed = false
    private var ownsAudio = false
    private var transcript = ""
    func listen(_ launch: @escaping (Route) -> Void) async {
        cancel()
        let id = token
        listening = true
        note = "Checking permissions…"
        let auth = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard token == id else { return }
        guard auth == .authorized, await AVAudioApplication.requestRecordPermission() else {
            cancel(); note = "Allow microphone and speech recognition in Settings."; return
        }
        guard token == id else { return }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-IN")), recognizer.isAvailable else {
            cancel(); note = "English speech unavailable. Use an assistant button."; return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP])
            try session.setActive(true)
            ownsAudio = true
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
            request.contextualStrings = Route.allCases.map(\.rawValue)
            request.shouldReportPartialResults = true
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                cancel(); note = "No microphone available."; return
            }
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
            installed = true
            try engine.start()
            note = "Say Dots, Duet, Muse or Gemini Live…"
            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let words = result?.bestTranscription.formattedString
                let done = result?.isFinal == true || error != nil
                Task { @MainActor in
                    guard let self, self.token == id else { return }
                    if let words { self.transcript = words; self.note = words }
                    if done { self.finish(launch) }
                }
            }
            try? await Task.sleep(for: .seconds(3))
            if token == id { finish(launch) }
        } catch { cancel(); note = "Microphone busy. End other calls and retry." }
    }
    private func finish(_ launch: (Route) -> Void) {
        let route = Route.heard(transcript)
        cancel()
        if let route { launch(route) } else { note = "Say just one assistant name." }
    }
    func cancel() {
        token = UUID()
        task?.cancel()
        task = nil
        engine.stop()
        if installed { engine.inputNode.removeTap(onBus: 0); installed = false }
        if ownsAudio {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            ownsAudio = false
        }
        transcript = ""
        listening = false
        note = ""
    }
}
