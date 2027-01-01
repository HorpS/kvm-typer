// Saved commands, with blanks like {IP} that are filled in when a snippet is used.
import SwiftUI
import UniformTypeIdentifiers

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
    @Published var editing: Snippet?
    @Published var editText = ""
    @Published var askDelete = false

    private let file = URL.applicationSupportDirectory.appending(path: "KVM Typer/snippets.json")

    init() {
        guard let data = try? Data(contentsOf: file) else { return }
        do { all = try JSONDecoder().decode([Snippet].self, from: data) }
        catch {
            // Keep a file that can't be read, instead of overwriting it with the next save.
            try? FileManager.default.moveItem(at: file, to: file.deletingPathExtension().appendingPathExtension("damaged-\(Int(Date().timeIntervalSince1970)).json"))
        }
    }

    func add(_ name: String, _ text: String) { save(Self.adding(Snippet(name: name, text: text), to: all)) }

    func edit(_ snippet: Snippet) {
        newName = snippet.name
        editText = snippet.text
        askDelete = false
        editing = snippet
    }

    func replace(_ old: Snippet, name: String, text: String) {
        save(Self.adding(Snippet(name: name, text: text), to: all.filter { $0 != old }))
    }

    func delete(_ snippet: Snippet) { save(all.filter { $0 != snippet }) }

    /// Never replaces another snippet: a second "Network" becomes "Network 2".
    static func adding(_ new: Snippet, to list: [Snippet]) -> [Snippet] {
        let wanted = tidy(new.name)
        guard !wanted.isEmpty else { return list }
        var name = wanted, n = 2
        while list.contains(where: { $0.name == name }) { name = "\(wanted) \(n)"; n += 1 }
        return (list + [Snippet(name: name, text: new.text)]).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// A name that fits on one menu line.
    static func tidy(_ name: String) -> String {
        String(name.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces).prefix(80))
    }

    /// Adds the snippets that aren't in the list yet, so importing the same file twice changes nothing.
    static func merging(_ found: [Snippet], into list: [Snippet]) -> [Snippet] {
        var list = list
        for snippet in found where !snippet.text.isEmpty {
            let name = tidy(snippet.name), text = Keys.normalize(snippet.text)
            let known = list.contains { $0.text == text && ($0.name == name || $0.name.hasPrefix(name + " ") && Int($0.name.dropFirst(name.count + 1)) != nil) }
            if !known { list = adding(Snippet(name: name, text: text), to: list) }
        }
        return list
    }

    // ---- Sharing the list: the same file format on Mac and Windows ----

    /// Both return what to tell the user, or nil if cancelled or if there is a `problem`.
    func export() -> String? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "KVM Typer snippets.json"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do { try Self.encoded(all).write(to: url, options: .atomic) }
        catch {
            problem = "The snippets couldn't be exported: \(error.localizedDescription)"
            return nil
        }
        return "Exported \(Self.counted(all.count))"
    }

    /// Adds the snippets from a file to the list.
    func importFile() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = "Choose a file with exported snippets. They are added to yours."
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        guard let data = try? Data(contentsOf: url), let found = try? JSONDecoder().decode([Snippet].self, from: data) else {
            problem = "This file has no KVM Typer snippets in it"
            return nil
        }
        let list = Self.merging(found, into: all)
        let new = list.count - all.count
        if new > 0 { save(list) }
        return problem != nil ? nil : new == 0 ? "No new snippets in this file" : "Added \(Self.counted(new))"
    }

    private static func counted(_ n: Int) -> String { "\(n) snippet\(n == 1 ? "" : "s")" }

    private static func encoded(_ snippets: [Snippet]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        return try encoder.encode(snippets)
    }

    private func save(_ snippets: [Snippet]) {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Self.encoded(snippets).write(to: file, options: .atomic)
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

/// Changes the name or text of a snippet, or deletes it.
struct EditSnippetView: View {
    let snippet: Snippet
    @ObservedObject var store: SnippetStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit snippet").font(.headline)
            TextField("Name", text: $store.newName).textFieldStyle(.roundedBorder)
            TextEditor(text: $store.editText)
                .font(.system(size: 13, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(height: 150)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
                .accessibilityLabel("Text")
            HStack {
                if store.askDelete {
                    Text("Delete it? This can't be undone.").font(.callout)
                    Spacer()
                    Button("Keep") { store.askDelete = false }.keyboardShortcut(.cancelAction)
                    Button("Delete", role: .destructive) { store.editing = nil; store.delete(snippet) }
                } else {
                    Button("Delete…") { store.askDelete = true }
                    Spacer()
                    Button("Cancel", role: .cancel) { store.editing = nil }.keyboardShortcut(.cancelAction)
                    Button("Save") { store.editing = nil; store.replace(snippet, name: store.newName, text: Keys.normalize(store.editText)) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(store.newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.editText.isEmpty)
                }
            }
        }
        .padding(20)
        .frame(width: 400)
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
