import AVFoundation

// The tap runs off the main actor. AVAudioConverter retains fractional resampling
// state across buffers. Send only owned PCM bytes across the callback boundary.
private final class MicrophonePCM: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let format: AVAudioFormat
    private let deliver: @Sendable (Data) -> Void
    init?(input: AVAudioFormat, deliver: @escaping @Sendable (Data) -> Void) {
        guard input.sampleRate > 0, input.channelCount > 0,
              let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: input, to: format) else { return nil }
        self.format = format
        self.converter = converter
        self.deliver = deliver
    }

    func install(on input: AVAudioInputNode) {
        let source = converter.inputFormat
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(source.sampleRate / 12), format: source) {
            [self] buffer, _ in
            let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * 16000 / source.sampleRate)) + 64
            guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
            var consumed = false
            let state = converter.convert(to: output, error: nil) { _, status in
                if consumed { status.pointee = .noDataNow; return nil }
                consumed = true
                status.pointee = .haveData
                return buffer
            }
            if state != .error, output.frameLength > 0, let samples = output.int16ChannelData?[0] {
                deliver(Data(bytes: samples, count: Int(output.frameLength) * 2))
            }
        }
    }
}

@MainActor
final class VisionAudio {
    enum Failure: Error { case headset, format }
    private let session = AVAudioSession.sharedInstance()
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
    private var installed = false
    private var ownsAudio = false
    private var selected: String?
    private var interruption: NSObjectProtocol?

    func prepare() throws {
        try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP])
        try session.setActive(true)
        ownsAudio = true
        let headsets = (session.availableInputs ?? []).filter { $0.portType == .bluetoothHFP }
        let current = session.currentRoute.inputs.first { $0.portType == .bluetoothHFP }
        guard let headset = current ?? (headsets.count == 1 ? headsets.first : nil) else { throw Failure.headset }
        selected = headset.uid
        try session.setPreferredInput(headset)
    }

    var routed: Bool {
        session.currentRoute.inputs.contains { $0.portType == .bluetoothHFP && $0.uid == selected } &&
        session.currentRoute.outputs.contains { $0.portType == .bluetoothHFP }
    }
    var name: String { session.currentRoute.inputs.first?.portName ?? "Bluetooth" }
    var running: Bool { engine.isRunning && routed }

    func start(microphone: @escaping @Sendable (Data) -> Void,
               interrupted: @escaping @MainActor @Sendable () -> Void) throws {
        guard routed else { throw Failure.headset }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        let input = engine.inputNode
        guard let mic = MicrophonePCM(input: input.outputFormat(forBus: 0), deliver: microphone) else {
            throw Failure.format
        }
        mic.install(on: input)
        installed = true
        interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
                                                               object: nil, queue: .main) { _ in
            Task { @MainActor in interrupted() }
        }
        engine.prepare()
        try engine.start()
    }

    var volume: Int { Int((session.outputVolume * 100).rounded()) }
    private(set) var pending = 0
    private var generation = UUID()

    // A short local sound uses the same 24 kHz PCM path as a Gemini reply.
    func chime() {
        let samples: [Int16] = (0..<9600).map { index in
            let envelope = min(1, Double(min(index, 9599 - index)) / 240)
            let phase = Double(index) * 2 * Double.pi * 660 / 24000
            return Int16(6000 * envelope * sin(phase))
        }
        play(samples.withUnsafeBytes { Data($0) }) { Trace.event("Vision test tone played") }
    }

    func play(_ pcm: Data, completed: @escaping @MainActor @Sendable () -> Void) {
        let count = pcm.count / 2
        guard running, count > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let output = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = buffer.frameCapacity
        pcm.withUnsafeBytes { bytes in
            for i in 0..<count {
                output[i] = Float(bytes.loadUnaligned(fromByteOffset: 2 * i, as: Int16.self)) / 32768
            }
        }
        pending += 1
        let group = generation
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == group else { return }
                self.pending -= 1
                completed()
            }
        }
        if !player.isPlaying { player.play() }
    }

    func flush() {
        generation = UUID()
        pending = 0
        if player.isPlaying { player.stop() }
    }
    func stop() {
        if let interruption { NotificationCenter.default.removeObserver(interruption) }
        interruption = nil
        flush()
        engine.stop()
        if installed { engine.inputNode.removeTap(onBus: 0); installed = false }
        if ownsAudio {
            try? session.setPreferredInput(nil)
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            ownsAudio = false
        }
    }
}
