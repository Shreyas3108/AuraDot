import SwiftUI

struct RouteEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var items: [ShortcutRoute]
    @State private var edit: ShortcutRoute?
    @State private var importing = false
    @State private var names = ""
    @State private var search = ""
    @State private var summary = ""
    let save: ([ShortcutRoute]) -> Void
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("New shortcut", systemImage: "plus.circle") {
                        edit = ShortcutRoute(shortcut: "", phrases: [])
                    }
                    Button("Import names", systemImage: "square.and.arrow.down") { importing = true }
                    if !summary.isEmpty { Text(summary).font(.footnote) }
                } footer: {
                    Text("Use the exact names in Apple Shortcuts. Imported shortcuts start with voice off. Tap one to set its spoken names.")
                }
                Section("Library") {
                    ForEach(items.filter { search.isEmpty || $0.shortcut.localizedStandardContains(search) || $0.phrases.joined(separator: " ").localizedStandardContains(search) }) { item in
                        Button { edit = item } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(item.shortcut).foregroundStyle(.primary)
                                    Text(item.enabled ? item.phrases.joined(separator: " · ") : "Tap only")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: item.enabled ? "mic.fill" : "mic.slash")
                                    .accessibilityLabel(item.enabled ? "Voice on" : "Voice off")
                            }.frame(minHeight: 44)
                        }
                        .swipeActions {
                            if item.id != Route.dot.id {
                                Button("Remove", role: .destructive) { items.removeAll { $0.id == item.id } }
                            }
                        }
                    }
                }
            }
            .searchable(text: $search, prompt: "Find a shortcut")
            .navigationTitle("Routes")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save(items); dismiss() } }
            }
            .sheet(item: $edit) { item in
                ShortcutForm(item: item, others: items.filter { $0.id != item.id }) { value in
                    if let i = items.firstIndex(where: { $0.id == value.id }) { items[i] = value }
                    else { items.append(value) }
                }
            }
            .sheet(isPresented: $importing) {
                NavigationStack {
                    Form {
                        Section("One Apple shortcut name per line") {
                            TextField("Paste names", text: $names, axis: .vertical)
                                .lineLimit(6...14).autocorrectionDisabled().textInputAutocapitalization(.never)
                        }
                        Text("On a Mac, run shortcuts list | pbcopy and paste here. Only names are imported. Nothing runs.")
                    }.navigationTitle("Import names")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { importing = false } }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Add") {
                                let additions = ShortcutRoute.additions(names, to: items)
                                items += additions
                                summary = "Added \(additions.count). Tap Save to keep changes."
                                importing = false
                                names = ""
                                search = ""
                            }.disabled(names.isEmpty)
                        }
                    }
                }
            }
        }
    }
}
