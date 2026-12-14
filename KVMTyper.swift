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

// MARK: - Theme

enum Theme {
    static let cyan = Color(red: 0.0, green: 0.92, blue: 1.0)
    static let violet = Color(red: 0.62, green: 0.40, blue: 1.0)
    static let magenta = Color(red: 1.0, green: 0.30, blue: 0.75)
    static let green = Color(red: 0.25, green: 1.0, blue: 0.6)
    static let amber = Color(red: 1.0, green: 0.68, blue: 0.2)
    static let red = Color(red: 1.0, green: 0.32, blue: 0.38)
    static let bgTop = Color(red: 0.03, green: 0.05, blue: 0.10)
    static let bgBottom = Color(red: 0.05, green: 0.07, blue: 0.16)
    static let text = Color.white.opacity(0.92)
    static let dim = Color.white.opacity(0.45)
    static let neon = LinearGradient(colors: [cyan, violet], startPoint: .leading, endPoint: .trailing)

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

struct Backdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.bgTop, Theme.bgBottom], startPoint: .top, endPoint: .bottom)
            Canvas { ctx, size in
                var p = Path()
                let step: CGFloat = 26
                for x in stride(from: 0, through: size.width, by: step) { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height)) }
                for y in stride(from: 0, through: size.height, by: step) { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y)) }
                ctx.stroke(p, with: .color(Theme.cyan.opacity(0.045)), lineWidth: 0.5)
            }
            RadialGradient(colors: [Theme.violet.opacity(0.22), .clear], center: .topTrailing, startRadius: 0, endRadius: 420)
            RadialGradient(colors: [Theme.cyan.opacity(0.12), .clear], center: .bottomLeading, startRadius: 0, endRadius: 380)
        }
        .ignoresSafeArea()
    }
}

/// Glass panel with a thin neon edge and a small caps caption.
struct Panel<Content: View, Accessory: View>: View {
    let title: String
    var glow: Color = Theme.cyan
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Rectangle().fill(glow).frame(width: 3, height: 10).shadow(color: glow, radius: 4)
                Text(title).font(Theme.mono(10, .semibold)).tracking(2.5).foregroundStyle(glow.opacity(0.9))
                Spacer(minLength: 4)
                accessory
            }
            content
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.035)))
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.ultraThinMaterial).opacity(0.4))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(LinearGradient(colors: [glow.opacity(0.55), Theme.violet.opacity(0.15), glow.opacity(0.25)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
    }
}

extension Panel where Accessory == EmptyView {
    init(title: String, glow: Color = Theme.cyan, @ViewBuilder content: () -> Content) {
        self.title = title; self.glow = glow; self.accessory = EmptyView(); self.content = content()
    }
}

struct NeonButtonStyle: ButtonStyle {
    var colors: [Color] = [Theme.cyan, Theme.violet]
    func makeBody(configuration: Configuration) -> some View { NeonBody(configuration: configuration, colors: colors) }

    struct NeonBody: View {
        let configuration: Configuration
        let colors: [Color]
        @Environment(\.isEnabled) var enabled
        let hoverState = State(initialValue: false)
        var hover: Bool { hoverState.wrappedValue }
        var body: some View {
            configuration.label
                .font(Theme.mono(14, .bold)).tracking(2)
                .foregroundStyle(enabled ? Color.black.opacity(0.85) : Theme.dim)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(enabled ? AnyShapeStyle(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                                      : AnyShapeStyle(Color.white.opacity(0.06))))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(enabled ? 0.35 : 0.08), lineWidth: 1))
                .shadow(color: enabled ? colors[0].opacity(hover ? 0.75 : 0.45) : .clear, radius: hover ? 16 : 10)
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .brightness(hover && enabled ? 0.06 : 0)
                .onHover { hoverState.wrappedValue = $0 }
                .animation(.easeOut(duration: 0.15), value: hover)
                .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
        }
    }
}

struct GhostButtonStyle: ButtonStyle {
    var color: Color = Theme.cyan
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.mono(11, .semibold)).tracking(1)
            .foregroundStyle(color)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(color.opacity(configuration.isPressed ? 0.25 : 0.08)))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(color.opacity(0.4), lineWidth: 1))
    }
}

struct StatusPill: View {
    let label: String, color: Color
    let pulseState = State(initialValue: false)
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
                .shadow(color: color, radius: pulseState.wrappedValue ? 6 : 2)
                .onAppear { withAnimation(.easeInOut(duration: 1).repeatForever()) { pulseState.wrappedValue = true } }
            Text(label).font(Theme.mono(10, .bold)).tracking(1.5).foregroundStyle(color)
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Capsule().fill(color.opacity(0.10)))
        .overlay(Capsule().strokeBorder(color.opacity(0.45), lineWidth: 1))
        .fixedSize()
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
        HStack(spacing: 10) {
            Text(title).font(Theme.mono(11, .medium)).tracking(1).foregroundStyle(Theme.dim)
                .lineLimit(1).frame(width: 92, alignment: .leading)
            Slider(value: snapped, in: range).tint(Theme.cyan).controlSize(.small)
            Text("\(Int(value))\(unit)")
                .font(Theme.mono(12, .semibold)).foregroundStyle(Theme.cyan)
                .frame(width: 62, alignment: .trailing)
        }
    }
}

struct NeonProgress: View {
    let value: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.07))
                Capsule().fill(Theme.neon)
                    .frame(width: max(6, g.size.width * value))
                    .shadow(color: Theme.cyan.opacity(0.8), radius: 6)
            }
        }
        .frame(height: 6)
        .animation(.linear(duration: 0.15), value: value)
    }
}

// MARK: - Main view

struct ContentView: View {
    @StateObject var typer = Typer()
    @FocusState var editorFocused: Bool
    @AppStorage("showSettings") var showSettings = true

    var lines: Int { typer.text.isEmpty ? 0 : typer.text.split(separator: "\n", omittingEmptySubsequences: false).count }
    var unsupported: [Character] { Keys.unsupported(in: Keys.normalize(typer.text)) }

    var status: (String, Color) {
        switch typer.phase {
        case .countdown: return ("ARMED", Theme.amber)
        case .typing: return ("TRANSMITTING", Theme.magenta)
        default: return typer.trusted ? ("READY", Theme.green) : ("NO ACCESS", Theme.red)
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            header
            if !typer.trusted { permissionBanner.transition(.opacity.combined(with: .move(edge: .top))) }
            editor
            settings
            actionArea
        }
        .padding(.horizontal, 16)
        .padding(.top, 34)        // clears the window's traffic-light buttons
        .padding(.bottom, 16)
        .frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
        .background(Backdrop())
        .preferredColorScheme(.dark)
        .tint(Theme.cyan)
        .animation(.spring(duration: 0.35), value: typer.phase)
        .animation(.default, value: typer.trusted)
    }

    var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.black.opacity(0.4))
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Theme.neon, lineWidth: 1.5)
                Image(systemName: "keyboard").font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Theme.neon)
            }
            .frame(width: 42, height: 42)
            .shadow(color: Theme.cyan.opacity(0.5), radius: 8)

            VStack(alignment: .leading, spacing: 3) {
                Text("KVM//TYPER").font(Theme.mono(18, .heavy)).tracking(3)
                    .foregroundStyle(Theme.neon)
                Text("REMOTE KEYSTROKE INJECTOR").font(Theme.mono(9, .medium)).tracking(2.5)
                    .foregroundStyle(Theme.dim).lineLimit(1)
            }
            Spacer(minLength: 8)
            StatusPill(label: status.0, color: status.1).id(status.0)
        }
    }

    var permissionBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.trianglebadge.exclamationmark").font(.title3)
                .foregroundStyle(Theme.amber).shadow(color: Theme.amber, radius: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text("ACCESS REQUIRED").font(Theme.mono(11, .bold)).tracking(2).foregroundStyle(Theme.amber)
                Text("Turn on KVM Typer in Privacy & Security → Accessibility.")
                    .font(.system(size: 12)).foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button("OPEN") { typer.openSettings() }.buttonStyle(GhostButtonStyle(color: Theme.amber))
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.amber.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.amber.opacity(0.45), lineWidth: 1))
    }

    var editor: some View {
        Panel(title: "INPUT BUFFER") {
            HStack(spacing: 6) {
                Button { typer.pasteFromClipboard() } label: { Label("PASTE", systemImage: "doc.on.clipboard") }
                Button { typer.text = "" } label: { Label("CLEAR", systemImage: "xmark") }
                    .disabled(typer.text.isEmpty)
            }
            .buttonStyle(GhostButtonStyle())
            .labelStyle(.titleAndIcon)
            .disabled(typer.busy)
        } content: {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $typer.text)
                    .font(Theme.mono(13))
                    .foregroundStyle(Theme.text)
                    .scrollContentBackground(.hidden)
                    .focused($editorFocused)
                    .disabled(typer.busy)
                if typer.text.isEmpty {
                    Text("› paste commands here_\n  each line is sent followed by ENTER")
                        .font(Theme.mono(13))
                        .foregroundStyle(Theme.cyan.opacity(0.35))
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            .padding(6)
            .frame(minHeight: 70, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.35)))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(editorFocused ? Theme.cyan.opacity(0.6) : Color.white.opacity(0.06), lineWidth: 1))
            .shadow(color: editorFocused ? Theme.cyan.opacity(0.25) : .clear, radius: 8)

            HStack(spacing: 12) {
                Text("LN \(lines)  ·  CH \(typer.text.count)")
                    .font(Theme.mono(10, .medium)).tracking(1).foregroundStyle(Theme.dim)
                    .lineLimit(1)
                if !unsupported.isEmpty {
                    Label("SKIP: \(String(unsupported.prefix(10)))", systemImage: "exclamationmark.triangle.fill")
                        .font(Theme.mono(10, .semibold)).foregroundStyle(Theme.amber)
                        .lineLimit(1).truncationMode(.tail).layoutPriority(-1)
                        .help("Only English letters, digits and standard symbols can be typed.")
                }
                Spacer(minLength: 0)
            }
        }
        .layoutPriority(1)
    }

    var settings: some View {
        Panel(title: "PARAMETERS", glow: Theme.violet) {
            Button {
                withAnimation(.snappy) { showSettings.toggle() }
            } label: {
                HStack(spacing: 8) {
                    if !showSettings {
                        Text("\(Int(typer.keyDelay))ms · \(Int(typer.lineDelay))ms · \(Int(typer.countdown))s")
                            .font(Theme.mono(10)).foregroundStyle(Theme.dim).lineLimit(1)
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.violet)
                        .rotationEffect(.degrees(showSettings ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } content: {
            if showSettings {
                VStack(spacing: 8) {
                    ParamRow(title: "KEY DELAY", value: $typer.keyDelay, range: 0...200, step: 5, unit: "ms")
                    ParamRow(title: "AFTER ENTER", value: $typer.lineDelay, range: 0...3000, step: 50, unit: "ms")
                    ParamRow(title: "COUNTDOWN", value: $typer.countdown, range: 1...15, step: 1, unit: "s")
                    Toggle(isOn: $typer.finalEnter) {
                        Text("SEND ENTER AFTER LAST LINE").font(Theme.mono(11, .medium)).tracking(1).foregroundStyle(Theme.dim)
                    }
                    .toggleStyle(.switch).controlSize(.mini)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(typer.busy)
                .transition(.opacity)
            }
        }
    }

    @ViewBuilder var actionArea: some View {
        switch typer.phase {
        case .countdown(let n):
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.08), lineWidth: 4)
                    Circle().trim(from: 0, to: Double(n) / max(typer.countdown, 1))
                        .stroke(Theme.amber, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: Theme.amber, radius: 5)
                        .animation(.linear(duration: 1), value: n)
                    Text("\(n)").font(Theme.mono(20, .heavy)).foregroundStyle(Theme.amber)
                        .contentTransition(.numericText())
                }
                .frame(width: 50, height: 50)
                VStack(alignment: .leading, spacing: 3) {
                    Text("ARMED").font(Theme.mono(13, .bold)).tracking(2).foregroundStyle(Theme.amber)
                    Text("Click into the KVM window now").font(.system(size: 12)).foregroundStyle(Theme.dim)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                Button("ABORT") { typer.stop() }.buttonStyle(GhostButtonStyle(color: Theme.red))
            }
            .frame(minHeight: 50)
            .transition(.opacity.combined(with: .move(edge: .bottom)))

        case .typing:
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("TRANSMITTING").font(Theme.mono(12, .bold)).tracking(2).foregroundStyle(Theme.magenta)
                        Spacer()
                        Text("\(typer.progress)/\(typer.total)").font(Theme.mono(12, .semibold)).foregroundStyle(Theme.cyan)
                    }
                    NeonProgress(value: Double(typer.progress) / Double(max(typer.total, 1)))
                }
                Button { typer.stop() } label: { Label("STOP", systemImage: "stop.fill") }
                    .buttonStyle(GhostButtonStyle(color: Theme.red))
            }
            .frame(minHeight: 50)
            .transition(.opacity)

        default:
            VStack(spacing: 8) {
                if case .done(let n) = typer.phase {
                    Text("✓ TRANSMISSION COMPLETE — \(n) CHARS")
                        .font(Theme.mono(11, .semibold)).tracking(1).foregroundStyle(Theme.green)
                        .shadow(color: Theme.green.opacity(0.6), radius: 4)
                        .lineLimit(1).minimumScaleFactor(0.7)
                } else if typer.phase == .stopped {
                    Text("■ ABORTED").font(Theme.mono(11, .semibold)).tracking(1).foregroundStyle(Theme.dim)
                }
                Button { editorFocused = false; typer.start() } label: {
                    Text("▶  TRANSMIT TO KVM").lineLimit(1).minimumScaleFactor(0.8)
                }
                .buttonStyle(NeonButtonStyle())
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
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 560, height: 640)
    }
}
