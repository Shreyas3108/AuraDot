import Foundation
precondition(Route.heard("call my DOT") == .dot)
precondition(Route.heard("Claude Duet") == .duet)
precondition(Route.heard("Gemini Live") == .gemini)
precondition(Route.heard("Muse") == .muse)
precondition(Route.heard("Dot or Muse") == nil)
precondition(Route.heard("dotted") == nil)
precondition(Route.url("  ") == nil)
precondition(Route.url(Route.dot.defaultName)?.absoluteString == "shortcuts://run-shortcut?name=Call%20Dot")
let test = "Muse & Dot #1"
let parts = URLComponents(url: Route.url(test)!, resolvingAgainstBaseURL: false)!
precondition(parts.queryItems?.count == 1 && parts.queryItems?.first?.value == test)
print("Route checks passed")
precondition(Route.heard("call my dots") == .dot)
precondition(Route.heard("Duet") == .duet)
precondition(Route.heard("please open Gemini Live") == .gemini)
precondition(Route.heard("Duet or Gemini Live") == nil)
precondition(Route.url("call my dots")?.absoluteString == "shortcuts://run-shortcut?name=call%20my%20dots")
var gate = LaunchGate()
let t = ContinuousClock.now
precondition(gate.receive(at: t))
precondition(gate.consume(active: true, at: t) == .waiting)
precondition(!gate.receive(at: t + .seconds(1)))
gate.finishAcknowledgement(for: t)
precondition(gate.consume(active: false, at: t + .seconds(1)) == .waiting)
precondition(gate.consume(active: true, at: t + .seconds(2)) == .launch)
precondition(gate.consume(active: true, at: t + .seconds(2)) == .idle)
precondition(!gate.receive(at: t + .seconds(3)))
precondition(gate.receive(at: t + .seconds(6)))
gate.finishAcknowledgement(for: t)
precondition(gate.consume(active: true, at: t + .seconds(7)) == .waiting)
precondition(gate.consume(active: true, at: t + .seconds(18)) == .expired)
print("Voice handoff checks passed")
precondition(Route.duet.defaultName == "Open Claude Duet")
precondition(Route.gemini.defaultName == "Open Gemini Live")
precondition(Route.muse.defaultName == "Open Muse")

let callback = URL(string: "https://example.org/auradot/callback")!
func allowed(_ link: String) -> Bool {
    MetaCallback.accepts(URL(string: link)!, expected: callback, diagnostic: false)
}
precondition(allowed("https://example.org/auradot/callback?example=1"))
precondition(allowed("https://example.org/auradot/callback/registration"))
precondition(!allowed("https://example.org/auradot/callback-other"))
precondition(!allowed("https://example.org/auradot/callback%2Fother"))
precondition(!allowed("https://example.org:8080/auradot/callback"))
precondition(!allowed("https://user@example.org/auradot/callback"))
precondition(!allowed("https://example.org.invalid/auradot/callback"))
precondition(!allowed("http://example.org/auradot/callback"))
precondition(!allowed("auraraylocal://registration"))
precondition(MetaCallback.accepts(URL(string: "auraraylocal://registration")!,
                                  expected: URL(string: "auraraylocal://")!, diagnostic: true))
print("Meta callback checks passed")

let builtins = ShortcutRoute.defaults
precondition(ShortcutRoute.validation(builtins) == nil)
precondition(ShortcutRoute.match("don't call Dots", in: builtins) == nil)
precondition(ShortcutRoute.match("please open CLAUDE duet!", in: builtins)?.id == Route.duet.id)
let imported = ShortcutRoute.additions("  Read Agenda  \r\nread agenda\n\n\(builtins[0].shortcut)\nHome + Work", to: builtins)
precondition(imported.count == 2 && imported.allSatisfy { !$0.enabled })
precondition(ShortcutRoute.match("Read agenda", in: imported) == nil)
var custom = imported[0]
custom.phrases = ["Agenda", "Daily brief"]
custom.enabled = true
precondition(ShortcutRoute.match("run daily brief.", in: builtins + [custom]) == custom)
precondition(ShortcutRoute.match("never mind", in: builtins + [custom]) == nil)
let collision = ShortcutRoute(shortcut: "Other", phrases: ["OPEN Agenda"])
precondition(ShortcutRoute.validation([custom, collision]) != nil)
precondition(ShortcutRoute.match("open agenda", in: [custom, collision]) == nil)
let encoded = try JSONEncoder().encode(builtins + imported)
let saved = try JSONDecoder().decode([ShortcutRoute].self, from: encoded)
precondition(saved == builtins + imported)
print("Custom route, import, collision and persistence checks passed")
