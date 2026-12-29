import SwiftUI

struct ShortcutForm: View {
    @Environment(\.dismiss) private var dismiss
    @State var item: ShortcutRoute
    let others: [ShortcutRoute]
    let save: (ShortcutRoute) -> Void
    @State private var aliases = ""
    private var draft: ShortcutRoute {
        var value = item
        value.shortcut = item.shortcut.trimmingCharacters(in: .whitespacesAndNewlines)
        value.phrases = aliases.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return value
    }
    var body: some View {
        let error = ShortcutRoute.validation(others + [draft])
        NavigationStack {
            Form {
                Section("Apple shortcut") {
                    TextField("Exact shortcut name", text: $item.shortcut).autocorrectionDisabled()
                    Link("Open Shortcuts", destination: URL(string: "shortcuts://")!)
                }
                Section {
                    Toggle("Allow voice launch", isOn: $item.enabled)
                    TextField("Spoken names", text: $aliases, axis: .vertical)
                        .lineLimit(2...8).autocorrectionDisabled()
                } footer: {
                    Text("Enter one name per line. Choose distinct names. Voice launch runs the shortcut immediately, so keep sensitive actions tap-only.")
                }
                if let error { Text(error).foregroundStyle(.orange) }
            }
            .navigationTitle("Shortcut")
            .onAppear { aliases = item.phrases.joined(separator: "\n") }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { save(draft); dismiss() }.disabled(error != nil)
                }
            }
        }
    }
}
