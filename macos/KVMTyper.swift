// KVM Typer — types pasted text into a remote (Java) KVM console as real key presses.
import SwiftUI
import AppKit
import ApplicationServices
import Carbon.HIToolbox
import IOKit.hidsystem

// MARK: - Keyboard engine

enum Keys {
    /// The key presses for each character on the server's keyboard.
    static var map = Layout.all[0].strokes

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

    private static func post(_ key: CGKeyCode, down: Bool, flags: CGEventFlags) {
        guard let ev = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down) else { return }
        ev.flags = flags
        ev.post(tap: Access.chosenAppsOnly ? .cgSessionEventTap : .cghidEventTap)
    }

    /// Returns false, without typing, if `interrupted` becomes true before the key goes down.
    static func type(_ c: Character, interrupted: () -> Bool) -> Bool {
        guard let stroke = map[c] else { return true }
        if interrupted() { return false }
        var flags: CGEventFlags = []
        func release() {
            for m in stroke.modifiers.reversed() where flags.contains(m.flag) { flags.remove(m.flag); post(m.code, down: false, flags: flags) }
        }
        for m in stroke.modifiers {
            flags.insert(m.flag)
            post(m.code, down: true, flags: flags); usleep(5_000)
            if interrupted() { release(); return false }
        }
        post(stroke.key, down: true, flags: flags); usleep(5_000)
        post(stroke.key, down: false, flags: flags)
        if !stroke.modifiers.isEmpty { usleep(5_000); release() }
        if stroke.dead {
            usleep(10_000)
            post(CGKeyCode(kVK_Space), down: true, flags: []); usleep(5_000)
            post(CGKeyCode(kVK_Space), down: false, flags: [])
        }
        return true
    }

    /// Presses one key by its code, held long enough for a booting server to notice.
    static func press(_ key: CGKeyCode, with modifiers: [Modifier] = []) {
        var flags: CGEventFlags = []
        for m in modifiers { flags.insert(m.flag); post(m.code, down: true, flags: flags); usleep(10_000) }
        post(key, down: true, flags: flags); usleep(50_000)
        post(key, down: false, flags: flags)
        for m in modifiers.reversed() { usleep(10_000); flags.remove(m.flag); post(m.code, down: false, flags: flags) }
    }

    /// Roughly how long typing one character takes, in seconds.
    static func cost(of c: Character, keyDelay: Double, lineDelay: Double) -> Double {
        (10 + 10 * Double(map[c]?.modifiers.count ?? 0) + (map[c]?.dead == true ? 20 : 0) + (c == "\n" ? lineDelay : keyDelay)) / 1000
    }
}

/// A key that can be pressed over and over, e.g. to catch a server's boot menu.
struct RepeatKey: Identifiable, Equatable {
    let id: String, code: CGKeyCode, hint: String

    static let all: [RepeatKey] = [
        .init(id: "F1", code: 122, hint: "Setup on Lenovo"),
        .init(id: "F2", code: 120, hint: "BIOS setup on Dell and Intel"),
        .init(id: "F3", code: 99, hint: ""),
        .init(id: "F4", code: 118, hint: ""),
        .init(id: "F5", code: 96, hint: ""),
        .init(id: "F6", code: 97, hint: "Boot menu on Intel"),
        .init(id: "F7", code: 98, hint: ""),
        .init(id: "F8", code: 100, hint: "Boot menu on ASUS"),
        .init(id: "F9", code: 101, hint: "Setup on HPE"),
        .init(id: "F10", code: 109, hint: "Lifecycle Controller on Dell"),
        .init(id: "F11", code: 103, hint: "Boot menu on Supermicro, Dell and HPE"),
        .init(id: "F12", code: 111, hint: "Boot menu on Lenovo, network boot on many others"),
        .init(id: "Del", code: 117, hint: "BIOS setup on Supermicro, ASUS and many others"),
        .init(id: "Ins", code: 114, hint: ""),
        .init(id: "Esc", code: 53, hint: ""),
        .init(id: "Enter", code: 36, hint: ""),
        .init(id: "Space", code: 49, hint: ""),
        .init(id: "Tab", code: 48, hint: ""),
    ]
}

/// "12 s", "2 min 5 s"
func timeText(_ seconds: Double) -> String {
    let s = max(1, Int(seconds.rounded(.up)))
    if s < 60 { return "\(s) s" }
    return s % 60 == 0 ? "\(s / 60) min" : "\(s / 60) min \(s % 60) s"
}

// MARK: - Permission

/// The macOS permission to press keys in other apps. Apple has renamed it twice.
enum Access {
    /// From macOS 27.3 it can be given for chosen apps only, which is all KVM Typer needs.
    static let perApp = ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: 27, minorVersion: 3, patchVersion: 0))

    /// macOS then drops keys sent the usual way, and only lets those through that are sent to the login session.
    static var chosenAppsOnly: Bool { perApp && !CGPreflightPostEventAccess() }

    static var place: String {
        if #available(macOS 27, *) { return "Device Control and Data Access" }
        return "Accessibility"
    }

    /// False if macOS would silently drop every key meant for this app. With "Ask First", this makes macOS ask.
    static func allows(_ pid: pid_t) -> Bool {
        guard chosenAppsOnly else { return true }
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXRoleAttribute as CFString, &value) != .apiDisabled
    }
}

// MARK: - Safety

/// The window that was in front when the countdown ended. Keys are only ever sent to this one.
struct TargetWindow {
    let pid: pid_t, number: Int
    /// The same window as the accessibility system sees it, which notices a switch sooner. Not every app reports it.
    let focused: AXUIElement?

    /// The window in front right now; nil for KVM Typer itself, the bare desktop or a locked screen.
    static func inFront() -> TargetWindow? {
        guard let pid = appInFront(), pid != getpid() else { return nil }
        if let session = CGSessionCopyCurrentDictionary() as? [String: Any],
           session["CGSSessionScreenIsLocked"] as? Bool == true { return nil }
        let windows = list([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID).filter {
            $0[kCGWindowOwnerPID as String] as? pid_t == pid && ($0[kCGWindowAlpha as String] as? Double ?? 1) > 0
        }
        // The list runs from front to back. Normal windows are on layer 0; menus and tooltips are above it.
        func layer(_ w: [String: Any]) -> Int { w[kCGWindowLayer as String] as? Int ?? 0 }
        guard let top = windows.first(where: { layer($0) == 0 }) ?? windows.first(where: { layer($0) > 0 }),
              let number = top[kCGWindowNumber as String] as? Int else { return nil }
        return TargetWindow(pid: pid, number: number, focused: element(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute))
    }

    var isInFront: Bool {
        guard let now = Self.inFront(), now.pid == pid, now.number == number else { return false }
        guard let focused, let other = now.focused else { return true }
        return CFEqual(focused, other)
    }

    /// Brings the window back to the front.
    func activate() {
        if let focused {
            AXUIElementSetMessagingTimeout(focused, 0.5)   // don't freeze along with an app that isn't answering
            AXUIElementPerformAction(focused, kAXRaiseAction as CFString)
        }
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        NSApp.yieldActivation(to: app)
        app.activate()
    }

    var exists: Bool { !Self.list(.optionIncludingWindow, CGWindowID(number)).isEmpty }

    private static let system: AXUIElement = {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.15)   // don't wait long for an app that isn't answering
        return system
    }()

    /// The app that gets the keyboard. NSWorkspace can lag behind a little, so it's only the second choice.
    private static func appInFront() -> pid_t? {
        var pid: pid_t = 0
        if let app = element(system, kAXFocusedApplicationAttribute), AXUIElementGetPid(app, &pid) == .success { return pid }
        return NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    /// Set to false for the rest of a run when an app is too slow to answer, so typing doesn't slow down with it.
    static var askAccessibility = true

    private static func element(_ parent: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard askAccessibility else { return nil }
        var value: AnyObject?
        let asked = Date()
        let answer = AXUIElementCopyAttributeValue(parent, attribute as CFString, &value)
        if answer != .success && Date().timeIntervalSince(asked) > 0.1 { askAccessibility = false }
        guard answer == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func list(_ options: CGWindowListOption, _ window: CGWindowID) -> [[String: Any]] {
        CGWindowListCopyWindowInfo(options, window) as? [[String: Any]] ?? []
    }
}

/// What the user is doing with their own mouse and keyboard.
enum UserInput {
    /// A click may be about to bring another window to the front.
    static var clicking: Bool {
        [CGEventType.leftMouseDown, .rightMouseDown].contains {
            CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) < 0.25
        } || CGEventSource.buttonState(.hidSystemState, button: .left)
    }

    /// Held down, these would turn typed letters into shortcuts.
    static var holdingModifier: Bool {
        // Asks for each key, because the combined state forgets them when KVM Typer's own keys come through.
        [kVK_Control, kVK_RightControl, kVK_Option, kVK_RightOption, kVK_Command, kVK_RightCommand].contains {
            CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0))
        }
    }
}

enum CapsLock {
    private static let connection: io_connect_t = {
        var c: io_connect_t = 0
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &c)
        IOObjectRelease(service)
        return c
    }()

    static var isOn: Bool {
        var on = false
        return IOHIDGetModifierLockState(connection, Int32(kIOHIDCapsLockState), &on) == KERN_SUCCESS && on
    }
}

/// A key that KVM Typer reacts to in any window. It is only taken while it's needed.
final class HotKey {
    private let id: UInt32, pressed: () -> Void
    private var registered: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?

    init(id: UInt32, pressed: @escaping () -> Void) {
        self.id = id
        self.pressed = pressed
    }

    /// `modifiers` lists each combination to react to. Returns false if another app already uses the key.
    func enable(_ code: Int, modifiers: [Int]) -> Bool {
        disable()
        if handler == nil {
            var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
                let key = Unmanaged<HotKey>.fromOpaque(me!).takeUnretainedValue()
                var name = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                  MemoryLayout<EventHotKeyID>.size, nil, &name)
                guard name.id == key.id else { return OSStatus(eventNotHandledErr) }
                key.pressed()
                return noErr
            }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        for modifier in modifiers {
            var ref: EventHotKeyRef?
            let name = EventHotKeyID(signature: 0x4B564D54, id: id)   // "KVMT"
            if RegisterEventHotKey(UInt32(code), UInt32(modifier), name, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                registered.append(ref)
            }
        }
        return !registered.isEmpty
    }

    func disable() {
        registered.forEach { UnregisterEventHotKey($0) }
        registered = []
    }
}

// MARK: - Model

final class Typer: ObservableObject {
    enum Phase: Equatable { case idle, countdown(Int), typing, repeating, finished(String), stopped(String) }
    enum Mode: String { case text, key }
    enum Hold: String {
        case window = "Click back into the KVM window"
        case capsLock = "Turn off Caps Lock to go on"
        case modifier = "Let go of Control, Option and Command"
    }

    @Published var text = "" { didSet { if text != oldValue { unfinished = nil } } }
    @Published var hidden = false           // show dots instead of the text
    @Published var phase: Phase = .idle
    @Published var progress = 0
    @Published var total = 0
    @Published var secondsLeft = 0.0
    @Published var mode: Mode = .text   // not remembered: the app always opens ready for text
    @Published var trusted = AXIsProcessTrusted()
    @Published var hold: Hold?              // why typing is paused right now
    @Published var capsLock = CapsLock.isOn
    @Published var stopKeyWorks = false     // the stop key is active in every window
    @Published var lineDone: Int?           // waiting for the user after this line
    @Published var lineProblem: LineCheck.Result?   // or before pressing Enter, because it looks wrong
    @Published var canSeeScreen = Screen.allowed
    @Published var wantsScreen = false      // tried something that needs to see the screen
    @Published var reading = false          // recognizing text
    @Published var copiedText = ""
    @Published var showCopied = false
    @Published var nextKeyWorks = false
    @Published var waiting = false          // during {WAIT 5}
    @Published var unfinished: Unfinished?
    @Published var blockedApp: String?      // macOS doesn't let KVM Typer press keys in this app yet

    /// What was left when typing stopped, so it can go on from there.
    struct Unfinished {
        let steps: [Step], next: Int
        var line: Int { steps[next].line }
        /// Where the interrupted line starts.
        var lineStart: Int { steps.firstIndex { $0.line == line }! }
    }

    @AppStorage("keyDelay") var keyDelay: Double = 30
    @AppStorage("lineDelay") var lineDelay: Double = 300
    @AppStorage("countdown") var countdown: Double = 5
    @AppStorage("finalEnter") var finalEnter = true { didSet { unfinished = nil } }
    @AppStorage("lineByLine") var lineByLine = false
    @AppStorage("specialKeys") var specialKeys = true { didSet { unfinished = nil } }
    @AppStorage("layout") var layoutID = "us" { didSet { useLayout() } }
    @AppStorage("checkLines") var checkLines = false { didSet { if checkLines { prepareToSee() } } }
    @AppStorage("quickType") var quickType = false { didSet { updateQuickKey() } }
    @AppStorage("repeatKey") var repeatKeyID = "Del"
    @AppStorage("repeatEvery") var repeatEvery: Double = 300
    @AppStorage("repeatMinutes") var repeatMinutes: Double = 5

    var repeatKey: RepeatKey { RepeatKey.all.first { $0.id == repeatKeyID } ?? RepeatKey.all[0] }

    private var cancelled = false
    private var timer: Timer?
    private var nextRequested = false, comingBack = false
    private var target: TargetWindow?
    /// A single key on purpose: holding Ctrl or Cmd would mix into the typed text.
    private lazy var stopKey = HotKey(id: 1) { [weak self] in self?.stop() }
    private lazy var nextKey = HotKey(id: 2) { [weak self] in self?.nextRequested = true }
    private lazy var quickKey = HotKey(id: 3) { [weak self] in self?.typeClipboard() }

    /// Esc, unless Esc is the very key being repeated.
    var stopKeyName: String { mode == .key && repeatKey.id == "Esc" ? "Space" : "Esc" }

    var busy: Bool {
        if case .countdown = phase { return true }
        return phase == .typing || phase == .repeating || reading
    }

    private var accessReset = false

    init() {
        trusted = askForAccess()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            let t = AXIsProcessTrusted(), caps = CapsLock.isOn, sees = Screen.allowed
            if trusted != t { trusted = t }
            if capsLock != caps { capsLock = caps }
            if canSeeScreen != sees { canSeeScreen = sees }
        }
        useLayout()
        updateQuickKey()
        if checkLines && canSeeScreen { prepareToSee() }
    }

    /// macOS asks the user, and puts KVM Typer in the list.
    @discardableResult private func askForAccess() -> Bool {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    /// The switch can be on and still do nothing: macOS ties it to the signature of the copy it was turned on for,
    /// such as version 1.1. Only removing that entry helps, so it's done once before the user gets there.
    func openSettings() {
        // There, the entry can be the user's own list of apps, so it isn't touched. No link leads to the exact page.
        if Access.perApp {
            CGRequestPostEventAccess()   // so that System Settings can suggest KVM Typer
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension")!)
            return
        }
        let open = { [self] in
            askForAccess()
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
        guard !accessReset, let id = Bundle.main.bundleIdentifier else { return open() }
        accessReset = true
        DispatchQueue.global(qos: .userInitiated).async {
            let tool = Process()
            tool.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            tool.arguments = ["reset", "Accessibility", id]
            if !AXIsProcessTrusted(), (try? tool.run()) != nil { tool.waitUntilExit() }
            DispatchQueue.main.async(execute: open)
        }
    }

    func openScreenSettings() {
        Screen.ask()   // puts KVM Typer in the list
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    private func useLayout() {
        Keys.map = Layout.named(layoutID).strokes
        unfinished = nil
    }

    private func prepareToSee() {
        guard Screen.allowed else { return Screen.ask() }
        DispatchQueue.global(qos: .utility).async { Screen.warmUp() }
    }

    private func updateQuickKey() {
        guard quickType else { return quickKey.disable() }
        if !quickKey.enable(kVK_ANSI_V, modifiers: [controlKey | optionKey | cmdKey]) {
            phase = .stopped("⌃⌥⌘V is already used by another app")
        }
    }

    /// The shortcut: types the clipboard into the window in front, without a countdown.
    /// It doesn't press Enter at the end, because the text hasn't been looked at here.
    func typeClipboard() {
        guard !busy else { return }
        guard trusted else { return NSApp.activate() }
        let steps = Step.steps(for: NSPasteboard.general.string(forType: .string) ?? "", specialKeys: specialKeys, finalEnter: false)
        guard !steps.isEmpty else { phase = .stopped("The clipboard has no text"); return }
        mode = .text
        startTyping(steps, from: 0, now: true)
    }

    /// Lets the user draw a box on the screen and shows the text in it.
    func copyFromScreen() {
        guard canSeeScreen else { wantsScreen = true; return Screen.ask() }
        reading = true
        NSApp.hide(nil)   // out of the way of the console
        let nordic = ["dk", "no"].contains(layoutID)
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            Thread.sleep(forTimeInterval: 0.4)
            let picture = Screen.selectedPicture()
            DispatchQueue.main.async { NSApp.unhide(nil); NSApp.activate() }
            var text = picture.map { Screen.text(in: $0).joined(separator: "\n") }
            // A zero with a stroke is read as ø, which only Danish and Norwegian servers really show.
            if !nordic { text = text?.replacing("ø", with: "0").replacing("Ø", with: "0") }
            DispatchQueue.main.async {
                self.reading = false
                guard let text else { return }   // cancelled
                if text.isEmpty { self.phase = .stopped("No text found there"); return }
                self.copiedText = text
                self.showCopied = true
            }
        }
    }

    func pasteFromClipboard() {
        if let s = NSPasteboard.general.string(forType: .string) { text = s }
    }

    func stop() { cancelled = true }

    /// Goes on with the next line; the button brings the KVM window back to the front.
    func next() {
        comingBack = true
        nextRequested = true
        target?.activate()
    }

    /// Everything that will actually be sent.
    var prepared: [Step] { Step.steps(for: text, specialKeys: specialKeys, finalEnter: finalEnter) }

    enum Start { case beginning, whereStopped, interruptedLine }

    func start(from place: Start = .beginning) {
        guard trusted, !busy else { return }
        if mode == .key { return startRepeating() }
        guard let unfinished, place != .beginning else { return startTyping(prepared, from: 0) }
        startTyping(unfinished.steps, from: place == .whereStopped ? unfinished.next : unfinished.lineStart)
    }

    private func enableStopKey() {
        // Also with Shift, which KVM Typer itself holds for a moment while typing capitals.
        stopKeyWorks = stopKey.enable(stopKeyName == "Esc" ? kVK_Escape : kVK_Space, modifiers: [0, shiftKey])
    }

    private func disableKeys() {
        stopKey.disable()
        nextKey.disable()
        stopKeyWorks = false
        nextKeyWorks = false
    }

    /// Runs the countdown and then `work` in the background, for the window that is in front by then.
    /// `work` returns the result to show.
    private func run(now: Bool = false, _ work: @escaping (TargetWindow) -> Phase) {
        let cd = now ? 0 : Int(countdown)
        cancelled = false
        blockedApp = nil
        enableStopKey()
        phase = now ? .typing : .countdown(cd)
        // Keeps macOS from slowing the app down while another window is in front.
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Typing into the console")

        DispatchQueue.global(qos: .userInitiated).async { [self] in
            for i in stride(from: cd, to: 0, by: -1) {
                if cancelled { break }
                DispatchQueue.main.async { self.phase = .countdown(i) }
                pause(1)
            }
            let result: Phase
            TargetWindow.askAccessibility = true
            if cancelled { result = .stopped("Stopped") }
            else if let target = TargetWindow.inFront() {
                if Access.allows(target.pid) {
                    DispatchQueue.main.async { self.target = target }
                    result = work(target)
                } else {
                    let app = NSRunningApplication(processIdentifier: target.pid)?.localizedName ?? "this app"
                    DispatchQueue.main.async { self.blockedApp = app }
                    result = .stopped("Not started: \(app) isn't allowed yet")
                }
            }
            else { result = .stopped(now ? "Not started: click into the KVM window first" : "Not started: click into the KVM window during the countdown") }
            DispatchQueue.main.async {
                ProcessInfo.processInfo.endActivity(activity)
                self.disableKeys()
                self.hold = nil
                self.lineDone = nil
                self.lineProblem = nil
                self.waiting = false
                self.target = nil
                self.phase = result
            }
        }
    }

    /// Sleeps in short steps so that Stop works right away.
    private func pause(_ seconds: Double) {
        let end = Date().addingTimeInterval(seconds)
        while !cancelled {
            let left = end.timeIntervalSinceNow
            if left <= 0 { return }
            Thread.sleep(forTimeInterval: min(left, 0.05))
        }
    }

    /// Waits while another window is in front, a modifier key is held or, for text, Caps Lock is on.
    /// Returns nil when it's safe to press the next key, otherwise why to stop.
    private func waitUntilSafe(_ target: TargetWindow, text: Bool, until end: Date = .distantFuture) -> String? {
        func problem() -> Hold? {
            if !target.isInFront { return .window }
            if UserInput.holdingModifier { return .modifier }
            return text && CapsLock.isOn ? .capsLock : nil
        }
        // Holds the next key back for a moment around a click or shortcut, until it's clear which window it leads to.
        func settle() {
            let noticed = Date()
            while !cancelled && (UserInput.clicking || UserInput.holdingModifier) && Date().timeIntervalSince(noticed) < 1 {
                Thread.sleep(forTimeInterval: 0.01)
            }
        }
        settle()
        var found = problem()
        if found == nil && UserInput.clicking { settle(); found = problem() }   // clicked during the check itself
        guard var current = found else { return cancelled ? "" : nil }
        show(current)
        var safeSince: Date?
        while !cancelled && Date() < end {
            if !target.exists { return ": the KVM window was closed" }
            if let now = problem() {
                safeSince = nil
                if now != current { current = now; show(now) }
            } else if safeSince == nil {
                safeSince = Date()
            } else if Date().timeIntervalSince(safeSince!) > 0.7 {   // the window has settled in front again
                show(nil)
                return nil
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return ""
    }

    /// Shows or hides the pause. Esc belongs to the other window while typing is paused.
    private func show(_ newHold: Hold?) {
        DispatchQueue.main.async { [self] in
            hold = newHold
            if newHold == nil { enableStopKey() } else { disableKeys() }
        }
    }

    /// Compares the line just typed with what the KVM window shows. Returns nil if it looks right.
    private func checkLine(_ line: String, in target: TargetWindow) -> LineCheck.Result? {
        let started = Date()
        var worst: LineCheck.Result = .notFound
        // The console can be a moment behind, so look again before raising the alarm.
        while !cancelled {
            if let picture = Screen.picture(ofWindow: target.number) {
                worst = .notFound
                for size in [1, 1.5, 2.2, 0.8] {
                    guard !cancelled, let image = size == 1 ? picture : Screen.resized(picture, by: size) else { break }
                    let result = LineCheck.compare(line, with: Screen.text(in: image))
                    if result == .same { return nil }
                    if result == .different { worst = .different }
                }
            }
            if Date().timeIntervalSince(started) > 2 { return worst }
            pause(0.2)
        }
        return nil
    }

    /// Waits after a finished line until the user goes on. The keys only work while the KVM window
    /// is in front, so they stay free in every other window. Returns why to stop, or nil to go on.
    private func waitForNext(_ target: TargetWindow, line: Int, problem: LineCheck.Result? = nil) -> String? {
        nextRequested = false
        comingBack = false
        DispatchQueue.main.async {
            self.lineDone = line
            self.lineProblem = problem
            self.disableKeys()
            if problem != nil { NSSound.beep(); NSApp.requestUserAttention(.informationalRequest) }
        }
        var keysOn = false
        while !cancelled && !nextRequested {
            if !target.exists { return ": the KVM window was closed" }
            let inFront = target.isInFront
            if inFront != keysOn {
                keysOn = inFront
                DispatchQueue.main.async { [self] in
                    disableKeys()
                    guard inFront, lineDone != nil else { return }
                    enableStopKey()
                    nextKeyWorks = nextKey.enable(kVK_Return, modifiers: [cmdKey])
                }
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        DispatchQueue.main.async { self.lineDone = nil; self.lineProblem = nil; self.disableKeys(); self.enableStopKey() }
        if comingBack {
            // A window that has just come to the front can miss the first keys, so let it settle.
            let asked = Date()
            var inFrontSince: Date?
            while !cancelled && Date().timeIntervalSince(asked) < 3 {
                inFrontSince = target.isInFront ? inFrontSince ?? Date() : nil
                if let since = inFrontSince, Date().timeIntervalSince(since) > 0.7 { break }
                Thread.sleep(forTimeInterval: 0.05)
            }
        }
        return cancelled ? "" : nil
    }

    /// Sends one step. Returns false if a click came in between; then nothing was sent.
    private func send(_ step: Step) -> Bool {
        switch step.action {
        case .type(let c):
            return Keys.type(c, interrupted: { UserInput.clicking })
        case .press(let key, let modifiers):
            if UserInput.clicking { return false }
            // The stop key would react to our own Esc.
            let ownEsc = key == kVK_Escape
            if ownEsc { DispatchQueue.main.sync { self.stopKey.disable() } }
            Keys.press(key, with: modifiers)
            if ownEsc {
                usleep(80_000)
                DispatchQueue.main.sync { self.enableStopKey() }
            }
        case .wait(let seconds):
            let left = secondsLeftNow
            DispatchQueue.main.async { self.waiting = true }
            let end = Date().addingTimeInterval(seconds)
            while !cancelled && Date() < end {
                let gone = seconds - end.timeIntervalSinceNow
                DispatchQueue.main.async { self.secondsLeft = max(0, left - gone) }
                pause(min(0.5, max(0, end.timeIntervalSinceNow)))
            }
            DispatchQueue.main.async { self.waiting = false }
        }
        return true
    }

    private var secondsLeftNow: Double { DispatchQueue.main.sync { secondsLeft } }

    private func startTyping(_ steps: [Step], from first: Int, now: Bool = false) {
        guard first < steps.count else { return }
        let kd = keyDelay, ld = lineDelay, lineByLine = lineByLine, check = checkLines
        if check && !canSeeScreen {
            wantsScreen = true
            phase = .stopped("Not started: checking lines needs Screen Recording access")
            return
        }
        let costs = steps.map { $0.cost(keyDelay: kd, lineDelay: ld) }
        let estimate = costs[first...].reduce(0, +)
        let lines = steps.last!.line
        total = steps.count
        progress = first
        secondsLeft = estimate

        run(now: now) { [self] target in
            DispatchQueue.main.async { self.phase = .typing }
            var started = Date()
            var approved: Int?   // the user has looked at the line before this Enter
            var expected = 0.0, next = first, reason = ""
            typing: while next < steps.count {
                let step = steps[next]
                if check, step.isEnter, approved != next, let line = Step.typedLine(in: steps, before: next) {
                    let looking = Date()
                    if let problem = checkLine(line, in: target) {
                        if let stop = waitForNext(target, line: step.line, problem: problem) { reason = stop; break }
                        approved = next
                    }
                    started += Date().timeIntervalSince(looking)
                    if cancelled { break }
                }
                let checked = Date()
                while true {
                    if let stop = waitUntilSafe(target, text: true) { reason = stop; break typing }
                    let sending = Date()
                    let paused = sending.timeIntervalSince(checked)
                    guard send(step) else { continue }
                    if paused > 0.5 { started += paused }   // a pause doesn't count for the time left
                    break
                }
                if case .wait = step.action, cancelled { break }
                next += 1
                expected += costs[next - 1]
                if case .wait = step.action {} else { pause((step.isEnter ? ld : kd) / 1000) }
                if next % 4 == 0 || next == steps.count || step.isSpecial || step.isEnter {
                    // Correct the estimate by how fast it has really been going.
                    let elapsed = Date().timeIntervalSince(started)
                    let pace = elapsed > 1 ? elapsed / expected : 1
                    let left = max(0, (estimate - expected) * pace), n = next
                    DispatchQueue.main.async { self.progress = n; self.secondsLeft = left }
                }
                // An empty line has no result to look at.
                if lineByLine, next < steps.count, steps[next].line != step.line, !(step.isEnter && (next < 2 || steps[next - 2].line != step.line)) {
                    let waiting = Date()
                    if let stop = waitForNext(target, line: step.line) { reason = stop; break }
                    started += Date().timeIntervalSince(waiting)
                }
            }
            let end = next
            // Without Enter at the end, the last line is still waiting to be looked at.
            if check, end == steps.count, !steps[end - 1].isEnter, let line = Step.typedLine(in: steps, before: end), checkLine(line, in: target) == .different {
                DispatchQueue.main.async { self.unfinished = nil }
                return .stopped("Line \(lines) looks different on screen. Check it before pressing Enter")
            }
            DispatchQueue.main.async {
                self.unfinished = end > 0 && end < steps.count ? Unfinished(steps: steps, next: end) : nil
            }
            return end < steps.count ? .stopped("Stopped in line \(steps[end].line) of \(lines)\(reason)")
                                     : .finished("Done, \(lines == 1 ? "1 line" : "\(lines) lines") typed")
        }
    }

    private func startRepeating() {
        let key = repeatKey, every = repeatEvery / 1000, limit = repeatMinutes * 60
        progress = 0
        secondsLeft = limit

        run { [self] target in
            DispatchQueue.main.async { self.phase = .repeating }
            let end = Date().addingTimeInterval(limit)
            var presses = 0, reason = ""
            while Date() < end {
                if let stop = waitUntilSafe(target, text: false, until: end) { reason = stop; break }
                Keys.press(key.code)
                presses += 1
                let n = presses
                DispatchQueue.main.async { self.progress = n; self.secondsLeft = max(0, end.timeIntervalSinceNow) }
                pause(every)
            }
            let times = presses == 1 ? "once" : "\(presses) times"
            return Date() < end ? .stopped("Stopped after pressing \(key.id) \(times)\(reason)") : .finished("Done, pressed \(key.id) \(times)")
        }
    }
}

// MARK: - Views

/// The text found on the screen, to look over before copying it.
struct CopiedTextView: View {
    @ObservedObject var typer: Typer

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Text from the console").font(.headline)
            TextEditor(text: $typer.copiedText)
                .font(.system(size: 12, design: .monospaced))
                .frame(minHeight: 160)
            Text("Look it over first: 0 and O, 1 and l, and small symbols are easy to mix up.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { typer.showCopied = false }.keyboardShortcut(.cancelAction)
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(typer.copiedText, forType: .string)
                    typer.showCopied = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 460, height: 320)
    }
}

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

struct SwitchRow: View {
    let title: String
    @Binding var isOn: Bool
    var body: some View {
        HStack {
            Text(title).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}

struct ContentView: View {
    @StateObject var typer = Typer()
    @StateObject var snippets = SnippetStore()
    @FocusState var editorFocused: Bool
    @AppStorage("showSettings") var showSettings = true
    @AppStorage("pinned") var pinned = false

    /// A line break at the very end doesn't start another line.
    var lines: Int { typer.text.isEmpty ? 0 : typer.text.split(separator: "\n", omittingEmptySubsequences: false).count - (typer.text.hasSuffix("\n") ? 1 : 0) }
    var unsupported: [Character] { Keys.unsupported(in: Keys.normalize(typer.text)) }

    var status: (String, Color) {
        if typer.hold != nil || typer.lineDone != nil { return ("Paused", .primary) }
        if typer.reading { return ("Reading", .primary) }
        switch typer.phase {
        case .countdown: return ("Starting", .primary)
        case .typing: return ("Typing", .primary)
        case .repeating: return ("Pressing", .primary)
        default: return typer.trusted ? ("Ready", .primary) : ("No access", .secondary)
        }
    }

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            VStack(spacing: 14) {
                header
                if needsGuide {
                    permissionGuide("Let KVM Typer press keys", [
                        "Click **Open Settings** and choose **System & App Protection Override**.",
                        "Click **+** and choose **KVM Typer**. If it isn't listed, pick it from your Applications folder.",
                        "Click the blue **Choose Apps** button.",
                        "Pick only the apps that show your consoles, and set them to **At Any Time** (or **Always**).",
                    ], note: "Avoid **Override System Protections**. It would also open up your photos, mail and messages, which KVM Typer doesn't need. It's only a last resort for a console that can't be picked, such as some Java ones.")
                } else if let app = typer.blockedApp {
                    permissionGuide("macOS doesn't let KVM Typer type into \(app)", [
                        "If macOS just asked about it, allow it and start again.",
                        "Otherwise click **Open Settings** and choose **System & App Protection Override**.",
                        "Click **ⓘ** next to KVM Typer, add **\(app)** and set it to **At Any Time** (or **Always**).",
                    ])
                } else if !typer.trusted {
                    permissionBanner("Permission to press keys needed", "Turn on KVM Typer in Privacy & Security → \(Access.place). Already on? Click the button, then turn it on again.", typer.openSettings)
                } else if !typer.canSeeScreen && (typer.checkLines || typer.wantsScreen) {
                    permissionBanner("Screen Recording access needed", "Turn on KVM Typer in Privacy & Security → Screen Recording, then open it again.", typer.openScreenSettings)
                }
                if typer.mode == .text { editor } else { keyPicker }
                if !needsGuide { settings }   // leaves room for the steps
                actionArea
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 2)         // the title bar area above already clears the traffic-light buttons
        .padding(.bottom, 18)
        .frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
        .background(WindowLevelSetter(floating: pinned))
        .animation(.spring(duration: 0.4), value: typer.phase)
        .animation(.spring(duration: 0.4), value: typer.trusted)
        .animation(.spring(duration: 0.4), value: typer.blockedApp)
        .animation(.spring(duration: 0.3), value: typer.mode)
    }

    var header: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("KVM Typer").font(.title2.weight(.semibold))
                Text(typer.mode == .text ? "Types your text into a remote console" : "Keeps pressing one key in a remote console")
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
            Button { typer.mode = typer.mode == .text ? .key : .text } label: {
                Image(systemName: typer.mode == .text ? "repeat" : "text.cursor")
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .help(typer.mode == .text ? "Repeat a key, for boot menus and BIOS setup" : "Back to typing text")
            .accessibilityLabel(typer.mode == .text ? "Repeat a key" : "Back to typing text")
            .keyboardShortcut("r", modifiers: .command)
            .disabled(typer.busy)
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

    /// macOS 27.3 and later don't ask by themselves, and steer people towards far more access than needed.
    var needsGuide: Bool { Access.perApp && !typer.trusted }

    func permissionGuide(_ title: String, _ steps: [String], note: String? = nil) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.callout.weight(.semibold))
                ForEach(Array(steps.enumerated()), id: \.offset) { number, step in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(number + 1)").font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(width: 12)
                        Text(.init(step)).font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let note {
                    Text(.init(note)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Spacer()
                    Button("Open Settings", action: typer.openSettings).buttonStyle(.glass)
                }
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.97)))
    }

    func permissionBanner(_ title: String, _ hint: String, _ open: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.raised").foregroundStyle(.secondary).font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold))
                Text(hint)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button("Open Settings", action: open)
                .buttonStyle(.glass)
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .transition(.opacity.combined(with: .scale(scale: 0.97)))
    }

    var keyPicker: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Pressed again and again until you click Stop. Handy for catching a boot menu or BIOS setup while a server restarts.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 8) {
                    ForEach(RepeatKey.all) { key in
                        let selected = key == typer.repeatKey
                        Button { typer.repeatKeyID = key.id } label: {
                            Text(key.id)
                                .font(.callout.weight(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? Color.white : Color.primary)
                                .lineLimit(1).minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, minHeight: 28)
                                .background(selected ? Color.accentColor : Color.primary.opacity(0.08), in: .rect(cornerRadius: 9))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(key.hint)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                Text(typer.repeatKey.hint.isEmpty ? " " : "\(typer.repeatKey.id): \(typer.repeatKey.hint)")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .disabled(typer.busy)
        }
        .layoutPriority(1)
    }

    var countText: String {
        let steps = typer.prepared, keys = steps.filter(\.isSpecial).count
        var text = lines == 1 ? "1 line" : "\(lines) lines"
        // Special keys are named, so it's clear that {F2} won't be typed as text.
        text += keys == 0 ? " · \(typer.text.count) characters" : " · \(keys) special key\(keys == 1 ? "" : "s")"
        guard !steps.isEmpty else { return text }
        return text + " · about " + timeText(steps.reduce(0) { $0 + $1.cost(keyDelay: typer.keyDelay, lineDelay: typer.lineDelay) })
    }

    var settingsSummary: String {
        typer.mode == .text
            ? "\(Int(typer.keyDelay)) ms · \(Int(typer.lineDelay)) ms · \(Int(typer.countdown)) s"
            : "\(Int(typer.repeatEvery)) ms · \(Int(typer.repeatMinutes)) min · \(Int(typer.countdown)) s"
    }

    var editor: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                ZStack(alignment: .topLeading) {
                    if typer.hidden {
                        ScrollView {
                            Text(String(typer.text.map { $0.isNewline ? "\n" : "•" }))
                                .font(.system(size: 13, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.leading, 5)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Hidden text")
                    } else {
                        TextEditor(text: $typer.text)
                            .font(.system(size: 13, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .focused($editorFocused)
                            .disabled(typer.busy)
                    }
                    if typer.text.isEmpty {
                        Text(typer.hidden ? "Click Paste. The text stays hidden." : "Paste your commands here")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
                .frame(minHeight: 70, maxHeight: .infinity)

                HStack(spacing: 8) {
                    Text(countText)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if !unsupported.isEmpty {
                        Label(typer.hidden ? "Skips some" : "Skips \(String(unsupported.prefix(10)))", systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).layoutPriority(-1)
                            .help("The \(Layout.named(typer.layoutID).name) keyboard has no key for these. You can change it in ⋯ → Server keyboard.")
                    }
                    Spacer(minLength: 0)
                    if typer.hidden {
                        Button { typer.hidden = false } label: { Image(systemName: "eye.slash") }
                            .help("Show the text")
                            .accessibilityLabel("Show the text")
                    }
                    snippetMenu
                    moreMenu
                    Button { typer.pasteFromClipboard() } label: { Label("Paste", systemImage: "doc.on.clipboard") }
                        .keyboardShortcut(typer.hidden ? KeyboardShortcut("v", modifiers: .command) : nil)   // the dots can't take a paste themselves
                    Button { typer.text = "" } label: { Image(systemName: "xmark") }
                        .help("Clear")
                        .accessibilityLabel("Clear")
                        .disabled(typer.text.isEmpty)
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(typer.busy)
            }
        }
        .layoutPriority(1)
    }

    /// The user's own saved commands.
    var snippetMenu: some View {
        Menu {
            Section(snippets.all.isEmpty ? "No snippets yet" : "Snippets") {
                ForEach(snippets.all) { snippet in
                    Button(snippet.name) { use(snippet) }
                }
            }
            Section {
                Button("Save text as snippet…") { snippets.newName = ""; snippets.naming = true }
                    .disabled(typer.text.isEmpty || typer.hidden)
                Menu("Edit snippet") {
                    ForEach(snippets.all) { snippet in
                        Button(snippet.name + "…") { snippets.edit(snippet) }
                    }
                }
                .disabled(snippets.all.isEmpty)
            }
            Section {
                Button("Import snippets…") { if let result = snippets.importFile() { typer.phase = .finished(result) } }
                Button("Export snippets…") { if let result = snippets.export() { typer.phase = .finished(result) } }.disabled(snippets.all.isEmpty)
            }
        } label: { Image(systemName: "bookmark").frame(width: 14, height: 14) }
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Snippets: commands you saved")
        .accessibilityLabel("Snippets")
        .sheet(isPresented: $snippets.naming) { NameSnippetView(store: snippets, text: typer.text) }
        .sheet(item: $snippets.editing) { EditSnippetView(snippet: $0, store: snippets) }
        .sheet(item: $snippets.filling) { snippet in
            FillBlanksView(snippet: snippet, store: snippets) { addText($0) }
        }
        .onChange(of: snippets.problem) { _, problem in
            guard let problem else { return }
            typer.phase = .stopped(problem)
            snippets.problem = nil
        }
    }

    /// Special keys, server keyboard and hiding, out of the way until they're needed.
    var moreMenu: some View {
        Menu {
            Section("Special keys") {
                Menu("Insert key") {
                    ForEach(SpecialKeys.menu, id: \.self) { group in
                        ForEach(group, id: \.self) { key in Button(key) { insert(key) } }
                        Divider()
                    }
                }
                .disabled(typer.hidden)
                Toggle("Press keys written like {F2}", isOn: $typer.specialKeys)
            }
            Section("Console") {
                Button("Copy text from the console…") { typer.copyFromScreen() }
                Menu("Server keyboard") {
                    Picker("Server keyboard", selection: $typer.layoutID) {
                        ForEach(Layout.all) { Text($0.name).tag($0.id) }
                    }
                    .pickerStyle(.inline).labelsHidden()
                }
                Toggle("Type the clipboard with ⌃⌥⌘V", isOn: $typer.quickType)
            }
            Section { Toggle("Hide text", isOn: $typer.hidden) }
        } label: { Image(systemName: "ellipsis").frame(width: 14, height: 14) }
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Special keys, server keyboard, copy text from the console")
        .accessibilityLabel("More")
        .sheet(isPresented: $typer.showCopied) { CopiedTextView(typer: typer) }
    }

    func use(_ snippet: Snippet) {
        if snippet.blanks.isEmpty { return addText(snippet.text) }
        snippets.values = [:]
        snippets.filling = snippet
    }

    /// Adds a snippet below what is already there.
    func addText(_ new: String) {
        typer.text += (typer.text.isEmpty || typer.text.hasSuffix("\n") ? "" : "\n") + new
    }

    /// Puts a special key where the cursor is.
    func insert(_ key: String) {
        typer.specialKeys = true
        if let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isEditable {
            editor.insertText(key, replacementRange: editor.selectedRange())
        } else { typer.text += key }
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
                            Text(settingsSummary)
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
                        if typer.mode == .text {
                            ParamRow(title: "Key delay", value: $typer.keyDelay, range: 0...200, step: 5, unit: "ms")
                            ParamRow(title: "After Enter", value: $typer.lineDelay, range: 0...3000, step: 50, unit: "ms")
                        } else {
                            ParamRow(title: "Press every", value: $typer.repeatEvery, range: 100...2000, step: 50, unit: "ms")
                            ParamRow(title: "Stop after", value: $typer.repeatMinutes, range: 1...30, step: 1, unit: "min")
                        }
                        ParamRow(title: "Countdown", value: $typer.countdown, range: 1...15, step: 1, unit: "s")
                        if typer.mode == .text {
                            SwitchRow(title: "Press Enter after the last line", isOn: $typer.finalEnter)
                            SwitchRow(title: "Check each line before pressing Enter", isOn: $typer.checkLines)
                                .help("Compares it with the screen and stops if letters, digits or slashes are missing")
                            SwitchRow(title: "Wait after each line to check the result", isOn: $typer.lineByLine)
                        }
                    }
                    .disabled(typer.busy)
                    .transition(.opacity)
                }
            }
        }
    }

    /// Esc also works here, for when KVM Typer itself is in front.
    func stopButton(_ title: String) -> some View {
        Button { typer.stop() } label: {
            HStack(spacing: 6) {
                Text(title)
                if typer.stopKeyWorks { Text(typer.stopKeyName).foregroundStyle(.secondary) }
            }
        }
        .buttonStyle(.glass)
        .keyboardShortcut(.cancelAction)
        .help(typer.stopKeyWorks ? "Or press \(typer.stopKeyName) in any window" : "")
        .fixedSize()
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
                    Text(typer.mode == .text && typer.capsLock ? "Caps Lock is on, please turn it off"
                         : typer.mode == .text ? "Typing starts when the timer ends"
                         : "\(typer.repeatKey.id) is pressed when the timer ends").font(.caption).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                stopButton("Cancel")
            }
            .padding(12)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
            .transition(.opacity)

        case .typing where typer.lineDone != nil:
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    let line = typer.lineDone ?? 0
                    Text(typer.lineProblem == nil ? "Line \(line) done"
                         : typer.lineProblem == .different ? "Line \(line) looks different" : "Can't see line \(line)").font(.callout.weight(.semibold))
                    Text(typer.lineProblem == nil ? "Check the result, then go on"
                         : typer.lineProblem == .different ? "Check it on the screen" : "Normal for a password").font(.caption).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                stopButton("Stop")
                Button { typer.next() } label: {
                    HStack(spacing: 6) {
                        Text(typer.lineProblem == nil ? "Next line" : "Press Enter")
                        Text("⌘↩").opacity(0.7)
                    }
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .help(typer.nextKeyWorks ? "Or press Command-Return in the KVM window" : "")
                .fixedSize()
            }
            .padding(12)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
            .transition(.opacity)

        case .typing:
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(typer.hold != nil ? "Paused" : typer.waiting ? "Waiting…" : "Typing…").font(.callout.weight(.semibold))
                        Spacer()
                        Text(typer.hold?.rawValue ?? "\(typer.progress) / \(typer.total) · \(timeText(typer.secondsLeft)) left").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                    ProgressView(value: Double(typer.progress), total: Double(max(typer.total, 1))).tint(.primary)
                }
                stopButton("Stop")
            }
            .padding(12)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
            .transition(.opacity)

        case .repeating:
            HStack(spacing: 14) {
                ProgressView().controlSize(.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text(typer.hold == nil ? "Pressing \(typer.repeatKey.id)" : "Paused").font(.callout.weight(.semibold))
                    Text(typer.hold?.rawValue ?? "\(typer.progress) times · stops in \(timeText(typer.secondsLeft))")
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                stopButton("Stop")
            }
            .padding(12)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
            .transition(.opacity)

        default:
            VStack(spacing: 8) {
                if case .finished(let message) = typer.phase {
                    Label(message, systemImage: "checkmark")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                } else if case .stopped(let message) = typer.phase {
                    Label(message, systemImage: "stop.circle")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                if typer.capsLock && typer.mode == .text {
                    Label("Caps Lock is on. Turn it off before typing.", systemImage: "capslock")
                        .font(.caption.weight(.medium)).lineLimit(1)
                }
                if typer.mode == .text, let unfinished = typer.unfinished {
                    HStack(spacing: 8) {
                        if unfinished.lineStart != unfinished.next {
                            Button("Retype line \(unfinished.line)") { typer.start(from: .interruptedLine) }
                                .help("Clear the half-typed line in the console first")
                        }
                        Button("Start over") { typer.start() }
                    }
                    .buttonStyle(.glass)
                }
                Button { editorFocused = false; typer.start(from: .whereStopped) } label: {
                    Text(typer.mode == .key ? "Keep pressing \(typer.repeatKey.id)"
                         : typer.unfinished == nil ? "Type into KVM" : "Continue where it stopped")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled((typer.mode == .text && typer.prepared.isEmpty) || !typer.trusted)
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
        .defaultSize(width: 540, height: 660)
    }
}
