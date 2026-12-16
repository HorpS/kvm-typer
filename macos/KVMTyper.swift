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

/// Keeps the hosting window above other apps' windows while `floating` is true.
struct WindowLevelSetter: NSViewRepresentable {
    let floating: Bool
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async {
            view.window?.level = floating ? .floating : .normal
            view.window?.collectionBehavior = floating ? [.canJoinAllSpaces, .fullScreenAuxiliary] : []
        }
    }
}

struct GlassCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }
}

struct ParamRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>, step: Double, unit: String

    var snapped: Binding<Double> {
        Binding(get: { value }, set: { value = ($0 / step).rounded() * step })
    }
    var body: some View {
        HStack(spacing: 12) {
            Text(title).foregroundStyle(.secondary)
                .lineLimit(1).frame(width: 92, alignment: .leading)
            Slider(value: snapped, in: range).controlSize(.small)
            Text("\(Int(value)) \(unit)")
                .monospacedDigit()
                .frame(width: 62, alignment: .trailing)
        }
        .font(.callout)
    }
}

struct ContentView: View {
    @StateObject var typer = Typer()
    @FocusState var editorFocused: Bool
    @AppStorage("showSettings") var showSettings = true
    @AppStorage("pinned") var pinned = false

    var lines: Int { typer.text.isEmpty ? 0 : typer.text.split(separator: "\n", omittingEmptySubsequences: false).count }
    var unsupported: [Character] { Keys.unsupported(in: Keys.normalize(typer.text)) }

    var status: (String, Color) {
        switch typer.phase {
        case .countdown: return ("Starting", .primary)
        case .typing: return ("Typing", .primary)
        default: return typer.trusted ? ("Ready", .primary) : ("No access", .secondary)
        }
    }

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            VStack(spacing: 14) {
                header
                if !typer.trusted { permissionBanner.transition(.opacity.combined(with: .scale(scale: 0.97))) }
                editor
                settings
                actionArea
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 36)        // clears the window's traffic-light buttons
        .padding(.bottom, 18)
        .frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
        .background(WindowLevelSetter(floating: pinned))
                .animation(.spring(duration: 0.4), value: typer.phase)
        .animation(.spring(duration: 0.4), value: typer.trusted)
    }

    var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("KVM Typer").font(.title2.weight(.semibold))
                Text("Types your text into a remote console")
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                Circle().fill(status.1.opacity(0.7)).frame(width: 6, height: 6)
                Text(status.0).font(.caption.weight(.medium))
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .glassEffect(.regular, in: .capsule)
            .fixedSize()
            Button { pinned.toggle() } label: {
                Image(systemName: pinned ? "pin.fill" : "pin")
                    .rotationEffect(.degrees(pinned ? 0 : 45))
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .help(pinned ? "Unpin: stop keeping KVM Typer above other windows" : "Pin: keep KVM Typer above other windows")
            .keyboardShortcut("p", modifiers: .command)
            .animation(.spring(duration: 0.3), value: pinned)
        }
    }

    var permissionBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.raised").foregroundStyle(.secondary).font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Accessibility access needed").font(.callout.weight(.semibold))
                Text("Turn on KVM Typer in Privacy & Security → Accessibility.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button("Open Settings") { typer.openSettings() }
                .buttonStyle(.glass)
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    var editor: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $typer.text)
                        .font(.system(size: 13, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .focused($editorFocused)
                        .disabled(typer.busy)
                    if typer.text.isEmpty {
                        Text("Paste your commands here")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
                .frame(minHeight: 70, maxHeight: .infinity)

                HStack(spacing: 8) {
                    Text("\(lines) lines · \(typer.text.count) characters")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if !unsupported.isEmpty {
                        Label("Skips \(String(unsupported.prefix(10)))", systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).layoutPriority(-1)
                            .help("Only English letters, digits and standard symbols can be typed.")
                    }
                    Spacer(minLength: 0)
                    Button { typer.pasteFromClipboard() } label: { Label("Paste", systemImage: "doc.on.clipboard") }
                    Button { typer.text = "" } label: { Image(systemName: "xmark") }
                        .help("Clear")
                        .disabled(typer.text.isEmpty)
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(typer.busy)
            }
        }
        .layoutPriority(1)
    }

    var settings: some View {
        GlassCard {
            VStack(spacing: 12) {
                Button {
                    withAnimation(.spring(duration: 0.35)) { showSettings.toggle() }
                } label: {
                    HStack {
                        Text("Settings").font(.callout.weight(.semibold))
                        Spacer()
                        if !showSettings {
                            Text("\(Int(typer.keyDelay)) ms · \(Int(typer.lineDelay)) ms · \(Int(typer.countdown)) s")
                                .font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                        }
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(showSettings ? 0 : -90))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showSettings {
                    VStack(spacing: 10) {
                        ParamRow(title: "Key delay", value: $typer.keyDelay, range: 0...200, step: 5, unit: "ms")
                        ParamRow(title: "After Enter", value: $typer.lineDelay, range: 0...3000, step: 50, unit: "ms")
                        ParamRow(title: "Countdown", value: $typer.countdown, range: 1...15, step: 1, unit: "s")
                        Toggle(isOn: $typer.finalEnter) {
                            Text("Press Enter after the last line").font(.callout).foregroundStyle(.secondary)
                        }
                        .toggleStyle(.switch).controlSize(.small)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .disabled(typer.busy)
                    .transition(.opacity)
                }
            }
        }
    }

    @ViewBuilder var actionArea: some View {
        switch typer.phase {
        case .countdown(let n):
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(.quaternary, lineWidth: 4)
                    Circle().trim(from: 0, to: Double(n) / max(typer.countdown, 1))
                        .stroke(Color.primary.opacity(0.8), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: n)
                    Text("\(n)").font(.title3.weight(.semibold)).monospacedDigit()
                        .contentTransition(.numericText())
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Click into the KVM window").font(.callout.weight(.semibold))
                    Text("Typing starts when the timer ends").font(.caption).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                Button("Cancel") { typer.stop() }.buttonStyle(.glass)
            }
            .padding(12)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
            .transition(.opacity)

        case .typing:
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Typing…").font(.callout.weight(.semibold))
                        Spacer()
                        Text("\(typer.progress) / \(typer.total)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                    ProgressView(value: Double(typer.progress), total: Double(max(typer.total, 1))).tint(.primary)
                }
                Button { typer.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                    .buttonStyle(.glass)
            }
            .padding(12)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
            .transition(.opacity)

        default:
            VStack(spacing: 8) {
                if case .done(let n) = typer.phase {
                    Label("Done, \(n) characters typed", systemImage: "checkmark")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                } else if typer.phase == .stopped {
                    Label("Stopped", systemImage: "stop.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button { editorFocused = false; typer.start() } label: {
                    Text("Type into KVM")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(typer.text.isEmpty || !typer.trusted)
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
                // See-through window: the desktop shows through, blurred.
                .containerBackground(.ultraThinMaterial, for: .window)
        }
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 540, height: 620)
    }
}
