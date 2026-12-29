import Foundation

private final class DirectConnection: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
final class LiveSocket {
    private let session: URLSession
    private let allowCellular: Bool
    private var connection: URLSessionWebSocketTask?
    private var interaction: String?
    private var secret: String
    private var pending = 0
    private var resuming = false
    private(set) var ready = false
    var onEvent: (LiveProtocol.Event) -> Void = { _ in }
    var onSent: (Bool, Int) -> Void = { _, _ in }

    init(key: String, allowCellular: Bool) {
        secret = key
        self.allowCellular = allowCellular
        let configuration = URLSessionConfiguration.ephemeral
        configuration.allowsCellularAccess = allowCellular
        session = URLSession(configuration: configuration, delegate: DirectConnection(), delegateQueue: nil)
    }

    func connect() {
        var request = URLRequest(url: LiveProtocol.endpoint)
        request.allowsCellularAccess = allowCellular
        request.setValue(secret, forHTTPHeaderField: "x-goog-api-key")
        let task = session.webSocketTask(with: request)
        connection = task
        task.maximumMessageSize = 4 * 1024 * 1024
        task.resume()
        post(LiveProtocol.opening(resume: interaction), task: task, video: nil)
        Task { [weak self] in
            do {
                while let message = try? await task.receive() {
                    guard let self, self.connection === task else { return }
                    let bytes: Data
                    switch message {
                    case .data(let data): bytes = data
                    case .string(let string): bytes = Data(string.utf8)
                    @unknown default: continue
                    }
                    self.handle(LiveProtocol.read(bytes))
                }
                self?.failed(task)
            }
        }
    }

    private func handle(_ event: LiveProtocol.Event) {
        switch event {
        case .ready(let id):
            interaction = id ?? interaction
            ready = true
            resuming = false
        case .drain:
            guard interaction != nil, !resuming else { onEvent(.ended); return }
            ready = false
            resuming = true
            connection?.cancel(with: .normalClosure, reason: nil)
            connection = nil
            pending = 0
            connect()
        case .ignore: return
        default: break
        }
        onEvent(event)
    }

    func describe() {
        guard ready, let task = connection else { return }
        post(LiveProtocol.firstLook, task: task, video: nil)
    }

    func send(_ data: Data, video: Bool) {
        guard ready, let task = connection else { return }
        guard pending < 12 else { onEvent(.error("Upload stalled. Check cellular data and retry.")); return }
        post(LiveProtocol.media(data, video: video), task: task, video: video, size: data.count)
    }

    private func post(_ packet: [String: Any], task: URLSessionWebSocketTask, video: Bool?, size: Int = 0) {
        guard let json = try? JSONSerialization.data(withJSONObject: packet, options: .withoutEscapingSlashes) else {
            onEvent(.error("Could not encode Live request.")); return
        }
        pending += 1
        task.send(.string(String(decoding: json, as: UTF8.self))) { [weak self] error in
            Task { @MainActor in
                guard let self, self.connection === task else { return }
                self.pending -= 1
                if error != nil { self.failed(task) }
                else if let video { self.onSent(video, size) }
            }
        }
    }

    private func failed(_ task: URLSessionWebSocketTask) {
        guard connection === task else { return }
        let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
        if !allowCellular && status == 0 {
            onEvent(.error("Gemini could not connect with cellular blocked. Check Wi-Fi and try again."))
        } else {
            onEvent(.error(LiveProtocol.failure(String(status))))
        }
    }

    func close() {
        ready = false
        secret = ""
        let task = connection
        connection = nil
        task?.cancel(with: .normalClosure, reason: nil)
        session.invalidateAndCancel()
    }
}
