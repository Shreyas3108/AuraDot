import Foundation

@MainActor
enum Trace {
    // Only fixed operational labels. No shortcut names, speech, device identifiers or URLs.
    #if AURA_LAUNCH_TRACE
    private static var recent: [String] = []
    #endif
    static func event(_ message: String) {
        #if AURA_LAUNCH_TRACE
        let line = Date.now.formatted(.dateTime.hour().minute().second()) + " " + message
        recent.append(line)
        recent = Array(recent.suffix(60))
        FileHandle.standardError.write(Data(("AURA_LAUNCH " + line + "\n").utf8))
        let file = URL.cachesDirectory.appending(path: "AuraLaunchTrace.txt")
        try? recent.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        #endif
    }
}
