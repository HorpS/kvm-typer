// KVM Typer — types pasted text into a remote (Java) KVM console as real key presses.
import SwiftUI
import AppKit
import ApplicationServices

// MARK: - Keyboard engine (US layout)

enum Keys {
    static let map: [Character: (CGKeyCode, Bool)] = {
        var m: [Character: (CGKeyCode, Bool)] = [:]
        let letters: [(Character, CGKeyCode)] = [
            ("a",0),("s",1),("d",2),("f",3),("h",4),("g",5),("z",6),("x",7),("c",8),("v",9),
            ("b",11),("q",12),("w",13),("e",14),("r",15),("y",16),("t",17),("o",31),("u",32),
            ("i",34),("p",35),("l",37),("j",38),("k",40),("n",45),("m",46)]
        for (c, k) in letters { m[c] = (k, false); m[Character(c.uppercased())] = (k, true) }
        let plain: [(Character, CGKeyCode)] = [
            ("1",18),("2",19),("3",20),("4",21),("6",22),("5",23),("=",24),("9",25),("7",26),
            ("-",27),("8",28),("0",29),("]",30),("[",33),("'",39),(";",41),("\\",42),(",",43),
            ("/",44),(".",47),("`",50),(" ",49),("\t",48),("\n",36)]
        for (c, k) in plain { m[c] = (k, false) }
        let shifted: [(Character, CGKeyCode)] = [
            ("!",18),("@",19),("#",20),("$",21),("^",22),("%",23),("+",24),("(",25),("&",26),
            ("_",27),("*",28),(")",29),("}",30),("{",33),("\"",39),(":",41),("|",42),("<",43),
            ("?",44),(">",47),("~",50)]
        for (c, k) in shifted { m[c] = (k, true) }
        return m
    }()

    /// Undo "smart" punctuation that macOS text fields like to insert.
    static func normalize(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for (a, b) in [("“","\""),("”","\""),("„","\""),("‘","'"),("’","'"),("—","-"),("–","-"),("\u{00A0}"," "),("…","...")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t
    }

    static func unsupported(in s: String) -> [Character] {
        var seen = Set<Character>(), out: [Character] = []
        for c in s where map[c] == nil && !seen.contains(c) { seen.insert(c); out.append(c) }
        return out
    }

    private static func post(_ key: CGKeyCode, down: Bool, shift: Bool) {
        guard let ev = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down) else { return }
        ev.flags = shift ? .maskShift : []
        ev.post(tap: .cghidEventTap)
    }

    static func type(_ c: Character) {
        guard let (key, shift) = map[c] else { return }
        if shift { post(56, down: true, shift: true); usleep(5_000) }
        post(key, down: true, shift: shift); usleep(5_000)
        post(key, down: false, shift: shift)
        if shift { usleep(5_000); post(56, down: false, shift: false) }
    }
}

// MARK: - Model

final class Typer: ObservableObject {
    enum Phase: Equatable { case idle, countdown(Int), typing, done(Int), stopped }

    @Published var text = ""
    @Published var phase: Phase = .idle
    @Published var progress = 0
    @Published var total = 0
    @Published var trusted = AXIsProcessTrusted()

    @AppStorage("keyDelay") var keyDelay: Double = 30
    @AppStorage("lineDelay") var lineDelay: Double = 300
    @AppStorage("countdown") var countdown: Double = 5
    @AppStorage("finalEnter") var finalEnter = true

    private var cancelled = false
    private var timer: Timer?

    var busy: Bool {
        if case .countdown = phase { return true }
        return phase == .typing
    }

    init() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        trusted = AXIsProcessTrustedWithOptions(opts)
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            let t = AXIsProcessTrusted()
            if self?.trusted != t { self?.trusted = t }
        }
    }

    func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    func pasteFromClipboard() {
        if let s = NSPasteboard.general.string(forType: .string) { text = s }
    }

    func stop() { cancelled = true }

    func start() {
        var t = Keys.normalize(text)
        if !finalEnter { while t.hasSuffix("\n") { t.removeLast() } }
        guard !t.isEmpty, trusted else { return }
        let chars = Array(t).filter { Keys.map[$0] != nil }
        let kd = keyDelay, ld = lineDelay, cd = Int(countdown)
        cancelled = false
        total = chars.count
        progress = 0
        phase = .countdown(cd)

        DispatchQueue.global(qos: .userInitiated).async { [self] in
            for i in stride(from: cd, to: 0, by: -1) {
                if cancelled { break }
                DispatchQueue.main.async { self.phase = .countdown(i) }
                Thread.sleep(forTimeInterval: 1)
            }
            if !cancelled { DispatchQueue.main.async { self.phase = .typing } }
            for (i, c) in chars.enumerated() {
                if cancelled { break }
                Keys.type(c)
                if i % 4 == 0 || i == chars.count - 1 {
                    DispatchQueue.main.async { self.progress = i + 1 }
                }
                Thread.sleep(forTimeInterval: (c == "\n" ? ld : kd) / 1000)
            }
            DispatchQueue.main.async {
                self.phase = self.cancelled ? .stopped : .done(chars.count)
            }
        }
    }
}

// MARK: - Views

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.background.opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.quaternary))
    }
}

struct SliderRow: View {
    let icon: String, title: String
    @Binding var value: Double
    let range: ClosedRange<Double>, step: Double, unit: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 18)
            Text(title).lineLimit(1).frame(width: 90, alignment: .leading)
            Slider(value: $value, in: range, step: step)
            Text("\(Int(value)) \(unit)")
                .monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
        }
    }
}

struct ContentView: View {
    @StateObject var typer = Typer()
    @FocusState var editorFocused: Bool
    @AppStorage("showSettings") var showSettings = true

    var lines: Int { typer.text.isEmpty ? 0 : typer.text.split(separator: "\n", omittingEmptySubsequences: false).count }
    var unsupported: [Character] { Keys.unsupported(in: Keys.normalize(typer.text)) }

    var body: some View {
        VStack(spacing: 12) {
            header
            if !typer.trusted { permissionBanner }
            editor
            settings
            actionArea
        }
        .padding(16)
        .frame(minWidth: 380, minHeight: 400)
        .background(
            LinearGradient(colors: [Color.accentColor.opacity(0.10), .clear],
                           startPoint: .top, endPoint: .center)
                .ignoresSafeArea())
        .animation(.spring(duration: 0.35), value: typer.phase)
        .animation(.default, value: typer.trusted)
    }

    var header: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [.indigo, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "keyboard.fill").font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
            }
            .frame(width: 48, height: 48)
            .shadow(color: .blue.opacity(0.3), radius: 6, y: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text("KVM Typer").font(.title2.weight(.bold))
                Text("Paste commands, click Type, then click into the KVM window.")
                    .font(.callout).foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
    }

    var permissionBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield.fill").font(.title2).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Permission needed").font(.headline)
                Text("Turn on KVM Typer under Privacy & Security → Accessibility.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Open Settings") { typer.openSettings() }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(.orange.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.orange.opacity(0.35)))
    }

    var editor: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $typer.text)
                        .font(.system(size: 13, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .focused($editorFocused)
                        .disabled(typer.busy)
                    if typer.text.isEmpty {
                        Text("Paste your commands here…\n\nEach line is sent followed by Enter.")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
                .frame(minHeight: 60)

                Divider()
                HStack(spacing: 10) {
                    Label("\(lines) lines · \(typer.text.count) characters", systemImage: "text.alignleft")
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1)
                    if !unsupported.isEmpty {
                        Label("Will skip: \(String(unsupported.prefix(12)))", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(.orange)
                            .lineLimit(1).layoutPriority(-1)
                            .help("Only English letters, digits and standard symbols can be typed.")
                    }
                    Spacer()
                    Button { typer.pasteFromClipboard() } label: { Label("Paste", systemImage: "doc.on.clipboard") }
                    Button { typer.text = "" } label: { Label("Clear", systemImage: "trash") }
                        .disabled(typer.text.isEmpty)
                }
                .buttonStyle(.borderless)
                .disabled(typer.busy)
            }
        }
    }

    var settings: some View {
        Card {
            VStack(spacing: 10) {
                Button {
                    withAnimation(.snappy) { showSettings.toggle() }
                } label: {
                    HStack {
                        Image(systemName: "slider.horizontal.3").foregroundStyle(.secondary).frame(width: 18)
                        Text("Settings").font(.headline)
                        Spacer()
                        if !showSettings {
                            Text("\(Int(typer.keyDelay)) ms · \(Int(typer.lineDelay)) ms · \(Int(typer.countdown)) s")
                                .font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(showSettings ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if showSettings {
                SliderRow(icon: "speedometer", title: "Key delay", value: $typer.keyDelay, range: 0...200, step: 5, unit: "ms")
                SliderRow(icon: "return", title: "After Enter", value: $typer.lineDelay, range: 0...3000, step: 50, unit: "ms")
                SliderRow(icon: "timer", title: "Countdown", value: $typer.countdown, range: 1...15, step: 1, unit: "s")
                HStack {
                    Image(systemName: "arrow.turn.down.left").foregroundStyle(.secondary).frame(width: 18)
                    Toggle("Press Enter after the last line", isOn: $typer.finalEnter)
                    Spacer()
                }
                }
            }
            .disabled(typer.busy)
        }
    }

    @ViewBuilder var actionArea: some View {
        switch typer.phase {
        case .countdown(let n):
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(.quaternary, lineWidth: 5)
                    Circle().trim(from: 0, to: Double(n) / max(typer.countdown, 1))
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: n)
                    Text("\(n)").font(.title2.weight(.bold)).monospacedDigit()
                        .contentTransition(.numericText())
                }
                .frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Click into the KVM window now").font(.headline)
                    Text("Typing starts when the timer reaches zero.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { typer.stop() }.controlSize(.large)
            }
            .transition(.opacity.combined(with: .move(edge: .bottom)))

        case .typing:
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Typing…").font(.headline)
                        Spacer()
                        Text("\(typer.progress) / \(typer.total)").monospacedDigit().foregroundStyle(.secondary)
                    }
                    ProgressView(value: Double(typer.progress), total: Double(max(typer.total, 1)))
                }
                Button(role: .destructive) { typer.stop() } label: {
                    Label("Stop", systemImage: "stop.fill").frame(minWidth: 70)
                }
                .controlSize(.large)
            }
            .transition(.opacity)

        default:
            VStack(spacing: 10) {
                if case .done(let n) = typer.phase {
                    Label("Done — typed \(n) characters", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green).font(.callout.weight(.medium))
                } else if typer.phase == .stopped {
                    Label("Stopped", systemImage: "stop.circle.fill")
                        .foregroundStyle(.secondary).font(.callout.weight(.medium))
                }
                Button { editorFocused = false; typer.start() } label: {
                    Label("Type into KVM", systemImage: "keyboard.badge.ellipsis")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(typer.text.isEmpty || !typer.trusted)
                Text("⌘↩ to start").font(.caption2).foregroundStyle(.tertiary)
            }
            .transition(.opacity)
        }
    }
}

@main
struct KVMTyperApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 600, height: 680)
    }
}
