import AppIntents
import Foundation

struct AskAuraIntent: AppIntent {
    static var title: LocalizedStringResource = "Ask for a shortcut"
    static var description = IntentDescription("Open Aura and listen for a shortcut name.")
    static var openAppWhenRun: Bool { true }
    @MainActor func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: "askAuraAt")
        return .result()
    }
}

struct AuraShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AskAuraIntent(), phrases: [
            "Ask \(.applicationName) for a shortcut",
            "Run a shortcut with \(.applicationName)"
        ], shortTitle: "Ask for a shortcut", systemImageName: "waveform")
    }
}
