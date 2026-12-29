import Foundation

struct ShortcutRoute: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var shortcut: String
    var phrases: [String]
    var enabled = true

    static var defaults: [Self] {
        Route.allCases.map { route in
            let aliases: [String]
            switch route {
            case .dot: aliases = ["Dots", "Dot", "ChatGPT"]
            case .duet: aliases = ["Duet", "Claude", "Claude Duet"]
            case .gemini: aliases = ["Gemini", "Gemini Live"]
            case .muse: aliases = ["Muse"]
            }
            return Self(id: route.rawValue, shortcut: route.shortcut, phrases: aliases)
        }
    }
    var name: String { phrases.first ?? shortcut }
    var icon: String {
        switch Route(rawValue: id) {
        case .dot: "circle.dotted"
        case .duet: "waveform"
        case .gemini: "sparkles"
        case .muse: "bubble.left.and.bubble.right"
        default: "square.stack.3d.up"
        }
    }
    static func key(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                      locale: Locale(identifier: "en_US_POSIX"))
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
    static func match(_ text: String, in entries: [Self]) -> Self? {
        let phrase = key(text)
        guard !phrase.isEmpty, !["cancel","stop","never mind","nevermind"].contains(phrase) else { return nil }
        var candidates = Set([phrase])
        for prefix in ["open ", "run ", "start ", "call ", "call my ", "please open "] where phrase.hasPrefix(prefix) {
            candidates.insert(String(phrase.dropFirst(prefix.count)))
        }
        let hits = entries.filter { item in
            item.enabled && item.phrases.contains { candidates.contains(key($0)) }
        }
        return hits.count == 1 ? hits.first : nil
    }
    static func additions(_ lines: String, to existing: [Self]) -> [Self] {
        var names = Set(existing.map { $0.shortcut.lowercased() })
        return lines.split(whereSeparator: \.isNewline).compactMap { raw in
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, names.insert(value.lowercased()).inserted else { return nil }
            return Self(shortcut: value, phrases: [value], enabled: false)
        }
    }
    static func validation(_ entries: [Self]) -> String? {
        var seen = Set<String>()
        for entry in entries {
            guard Route.url(entry.shortcut) != nil else { return "Enter the exact Apple shortcut name." }
            guard entry.enabled else { continue }
            guard !entry.phrases.isEmpty else { return "Add a spoken name." }
            for phrase in entry.phrases {
                let k = key(phrase)
                guard !k.isEmpty, !["cancel","stop","never mind","nevermind"].contains(k) else {
                    return "Choose a spoken name other than a stop command."
                }
                guard seen.insert(k).inserted else { return "Choose a different name for “\(phrase)”. It’s already in use." }
            }
        }
        for entry in entries where entry.enabled {
            for phrase in entry.phrases where match(phrase, in: entries) == nil {
                return "“\(phrase)” could run more than one shortcut. Choose a clearer name."
            }
        }
        return nil
    }
    static let storage = "aura.routes.v1"
    static func load() -> [Self] {
        guard let data = UserDefaults.standard.data(forKey: storage),
              let items = try? JSONDecoder().decode([Self].self, from: data), !items.isEmpty else { return defaults }
        return items
    }
}
