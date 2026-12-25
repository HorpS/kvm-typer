// Saved commands, with blanks like {IP} that are filled in when a snippet is used.
import SwiftUI

struct Snippet: Codable, Identifiable, Equatable {
    var name: String, text: String
    var id: String { name }

    /// Names in capitals inside braces, like {IP} or {HOSTNAME}. Not special keys, and not ${VARIABLES}.
    var blanks: [String] {
        var found: [String] = []
        for match in text.matches(of: #/\$?\{([A-Z][A-Z0-9_]*)\}/#) where !match.output.0.hasPrefix("$") {
            let name = String(match.output.1)
            if SpecialKeys.parse(name) == nil && !found.contains(name) { found.append(name) }
        }
        return found
    }

    /// The text with the blanks filled in; blanks without a value stay as they are.
    func filled(_ values: [String: String]) -> String {
        text.replacing(#/\$?\{([A-Z][A-Z0-9_]*)\}/#) { match in
            let value = values[String(match.output.1)] ?? ""
            return match.output.0.hasPrefix("$") || value.isEmpty ? String(match.output.0) : value
        }
    }
}

/// Saved in ~/Library/Application Support/KVM Typer/snippets.json.
final class SnippetStore: ObservableObject {
    @Published private(set) var all: [Snippet] = []
    @Published var problem: String?

    // What the dialogs are working on
    @Published var naming = false
    @Published var newName = ""
    @Published var filling: Snippet?
    @Published var values: [String: String] = [:]
    @Published var deleting: Snippet?

    private let file = URL.applicationSupportDirectory.appending(path: "KVM Typer/snippets.json")

    init() {
        guard let data = try? Data(contentsOf: file) else { return }
        do { all = try JSONDecoder().decode([Snippet].self, from: data) }
        catch {
            // Keep a file that can't be read, instead of overwriting it with the next save.
            try? FileManager.default.moveItem(at: file, to: file.deletingPathExtension().appendingPathExtension("damaged-\(Int(Date().timeIntervalSince1970)).json"))
        }
    }

    func add(_ name: String, _ text: String) {
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return }
        // Never replaces another snippet: a second "Network" becomes "Network 2".
        var name = wanted, n = 2
        while all.contains(where: { $0.name == name }) { name = "\(wanted) \(n)"; n += 1 }
        save((all + [Snippet(name: name, text: text)]).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
    }

    func delete(_ snippet: Snippet) { save(all.filter { $0 != snippet }) }

    private func save(_ snippets: [Snippet]) {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = .prettyPrinted
            try encoder.encode(snippets).write(to: file, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            all = snippets
        } catch { problem = "The snippet couldn't be saved: \(error.localizedDescription)" }
    }
}

/// Asks for the name of a new snippet.
struct NameSnippetView: View {
    @ObservedObject var store: SnippetStore
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Save as snippet").font(.headline)
            TextField("Name", text: $store.newName).textFieldStyle(.roundedBorder)
            Text("Write a part that changes in capitals, like {IP}, and KVM Typer asks for it each time.\n\nSnippets are saved as plain text on this Mac, so don't put passwords in them.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { store.naming = false }.keyboardShortcut(.cancelAction)
                Button("Save") { store.naming = false; store.add(store.newName, text) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(store.newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 320)
    }
}

/// Asks for the blanks of a snippet.
struct FillBlanksView: View {
    let snippet: Snippet
    @ObservedObject var store: SnippetStore
    let insert: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(snippet.name).font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                ForEach(snippet.blanks, id: \.self) { blank in
                    GridRow {
                        Text(blank).foregroundStyle(.secondary)
                        TextField(blank, text: Binding(get: { store.values[blank] ?? "" }, set: { store.values[blank] = $0 }), prompt: Text(""))
                            .textFieldStyle(.roundedBorder).labelsHidden().frame(width: 220)
                    }
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { store.filling = nil }.keyboardShortcut(.cancelAction)
                Button("Insert") { insert(snippet.filled(store.values)); store.filling = nil }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }
}
