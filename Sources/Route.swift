import Foundation

// Match only our registered callback. Leave the URL (including query) intact for DAT.
enum MetaCallback {
    static func accepts(_ url: URL, expected: URL, diagnostic: Bool) -> Bool {
        guard url.scheme == expected.scheme, url.user == nil, url.password == nil else { return false }
        if diagnostic { return expected.scheme == "auraraylocal" }
        guard expected.scheme == "https", let host = expected.host,
              url.host == host, url.port == expected.port else { return false }
        let path = url.path(percentEncoded: true)
        let prefix = expected.path(percentEncoded: true)
        return !prefix.isEmpty && (path == prefix || path.hasPrefix(prefix + "/"))
    }
}

enum Route: String, CaseIterable, Identifiable {
    case dot = "Dot", duet = "Claude Duet", muse = "Muse", gemini = "Gemini Live"
    var id: String { rawValue }
    var defaultName: String {
        let key: String
        switch self {
        case .dot: key = "AuraDotShortcut"
        case .duet: key = "AuraDuetShortcut"
        case .gemini: key = "AuraGeminiShortcut"
        case .muse: return "Open Muse"
        }
        if let name = Bundle.main.object(forInfoDictionaryKey: key) as? String, !name.isEmpty {
            return name
        }
        return self == .dot ? "Call Dot" : "Open " + rawValue
    }
    var shortcut: String {
        get { UserDefaults.standard.string(forKey: "route." + rawValue) ?? defaultName }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: "route." + rawValue) }
    }
    static func url(_ name: String) -> URL? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        var parts = URLComponents()
        parts.scheme = "shortcuts"
        parts.host = "run-shortcut"
        parts.queryItems = [URLQueryItem(name: "name", value: clean)]
        return parts.url
    }
    static func heard(_ text: String) -> Route? {
        guard let hit = ShortcutRoute.match(text, in: ShortcutRoute.defaults) else { return nil }
        return Route(rawValue: hit.id)
    }
}

// Use monotonic time. A scene transition or a late acknowledgement must never
// replay a call. DAT 1.2 supplies no invocation ID, so coalesce short bursts.
struct LaunchGate {
    private var pending: ContinuousClock.Instant?
    private var lastRequest: ContinuousClock.Instant?
    private var acknowledged = false

    mutating func receive(at time: ContinuousClock.Instant) -> Bool {
        if let lastRequest, time - lastRequest < .seconds(3) { return false }
        if let pending, time - pending < .seconds(12) { return false }
        pending = time
        lastRequest = time
        acknowledged = false
        return true
    }

    mutating func finishAcknowledgement(for time: ContinuousClock.Instant) {
        if time == pending { acknowledged = true }
    }

    enum Outcome { case idle, waiting, expired, launch }
    mutating func consume(active: Bool, at now: ContinuousClock.Instant) -> Outcome {
        guard let pending else { return .idle }
        if now - pending >= .seconds(12) {
            self.pending = nil
            return .expired
        }
        guard acknowledged, active else { return .waiting }
        self.pending = nil
        lastRequest = now
        return .launch
    }
}

// Prefer Meta's choice. If it has not settled after a second, explicitly
// select only a single connected pair. DAT still validates eligibility.
enum CameraChoice {
    static func pick<ID: Equatable>(connected: [ID], automatic: ID?, attempt: Int) -> ID? {
        if let automatic, connected.contains(automatic) { return automatic }
        guard attempt >= 4, connected.count == 1 else { return nil }
        return connected.first
    }
}
