// Turns the text into the things to send: characters, special keys like {F2} or {CTRL+C}, and pauses like {WAIT 5}.
import Carbon.HIToolbox
import Foundation
import IOKit.hidsystem

struct Step {
    enum Action {
        case type(Character)
        case press(CGKeyCode, [Modifier])
        case wait(Double)
    }
    let action: Action
    let line: Int   // counted from 1

    var isEnter: Bool { if case .type("\n") = action { return true } else { return false } }
    var isSpecial: Bool { if case .type = action { return false } else { return true } }

    /// Roughly how long this takes, in seconds.
    func cost(keyDelay: Double, lineDelay: Double) -> Double {
        switch action {
        case .type(let c): return Keys.cost(of: c, keyDelay: keyDelay, lineDelay: lineDelay)
        case .press(_, let modifiers): return (60 + 20 * Double(modifiers.count) + keyDelay) / 1000
        case .wait(let seconds): return seconds
        }
    }

    /// The steps for `text`. Each line ends with Enter, except lines made only of special keys:
    /// there, {ENTER} says when Enter is wanted.
    static func steps(for text: String, specialKeys: Bool, finalEnter: Bool) -> [Step] {
        var text = Keys.normalize(text)
        if !finalEnter { while text.hasSuffix("\n") { text.removeLast() } }
        if finalEnter && !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        var steps: [Step] = []
        for (i, line) in lines.enumerated() {
            let actions = specialKeys ? SpecialKeys.actions(in: line) : line.map { .type($0) }
            let own = actions.map { Step(action: $0, line: i + 1) }
            steps += own.filter { if case .type(let c) = $0.action { return Keys.map[c] != nil } else { return true } }
            let onlySpecial = !own.isEmpty && own.allSatisfy(\.isSpecial)
            if i < lines.count - 1 && !onlySpecial { steps.append(Step(action: .type("\n"), line: i + 1)) }
        }
        return steps
    }

    /// The text typed in the line that ends at `end`, if it can be compared with the screen:
    /// special keys and Tab change the line in ways that can't be foreseen.
    static func typedLine(in steps: [Step], before end: Int) -> String? {
        guard end > 0 else { return nil }
        let number = steps[end - 1].line
        var line = ""
        for step in steps[..<end].reversed() {
            guard step.line == number else { break }
            switch step.action {
            case .type("\t"), .press: return nil
            case .type(let c): line.append(c)
            case .wait: break
            }
        }
        line = String(line.reversed())
        return LineCheck.canCheck(line) ? line : nil
    }
}

enum Modifier: String {
    case ctrl = "CTRL", alt = "ALT", shift = "SHIFT", altGr = "ALTGR"

    var code: CGKeyCode { CGKeyCode([.ctrl: kVK_Control, .alt: kVK_Option, .shift: kVK_Shift, .altGr: kVK_RightOption][self]!) }
    var flag: CGEventFlags {
        switch self {
        case .ctrl: return .maskControl
        case .alt: return .maskAlternate
        case .shift: return .maskShift
        case .altGr: return [.maskAlternate, CGEventFlags(rawValue: UInt64(NX_DEVICERALTKEYMASK))]   // says that it's the right one
        }
    }
}

enum SpecialKeys {
    static let codes: [String: Int] = [
        "F1": kVK_F1, "F2": kVK_F2, "F3": kVK_F3, "F4": kVK_F4, "F5": kVK_F5, "F6": kVK_F6,
        "F7": kVK_F7, "F8": kVK_F8, "F9": kVK_F9, "F10": kVK_F10, "F11": kVK_F11, "F12": kVK_F12,
        "DEL": kVK_ForwardDelete, "INS": kVK_Help, "ESC": kVK_Escape, "ENTER": kVK_Return, "TAB": kVK_Tab,
        "SPACE": kVK_Space, "BACKSPACE": kVK_Delete, "UP": kVK_UpArrow, "DOWN": kVK_DownArrow,
        "LEFT": kVK_LeftArrow, "RIGHT": kVK_RightArrow, "HOME": kVK_Home, "END": kVK_End,
        "PGUP": kVK_PageUp, "PGDN": kVK_PageDown,
    ]

    /// Offered in the menu, grouped the way they are shown.
    static let menu = [
        ["{UP}", "{DOWN}", "{LEFT}", "{RIGHT}"],
        ["{ENTER}", "{ESC}", "{TAB}", "{SPACE}", "{BACKSPACE}", "{DEL}"],
        ["{F1}", "{F2}", "{F10}", "{F11}", "{F12}"],
        ["{CTRL+C}", "{CTRL+D}", "{CTRL+ALT+DEL}", "{CTRL+ALT+F2}"],
        ["{WAIT 5}"],
    ]

    /// Splits a line into characters and special keys. Anything in braces that isn't exactly
    /// a known key, and anything after a $ (like ${HOME}), is typed as it is.
    static func actions(in line: Substring) -> [Step.Action] {
        var actions: [Step.Action] = [], rest = line, previous: Character?
        while let c = rest.first {
            if c == "{", previous != "$", let end = rest.prefix(24).firstIndex(of: "}"),
               let found = parse(String(rest[rest.index(after: rest.startIndex)..<end])) {
                actions += found
                rest = rest[rest.index(after: end)...]
                previous = "}"
            } else {
                actions.append(.type(c))
                rest = rest.dropFirst()
                previous = c
            }
        }
        return actions
    }

    /// "F2", "DOWN 3", "CTRL+ALT+DEL", "WAIT 5"; nil for anything else.
    static func parse(_ name: String) -> [Step.Action]? {
        let words = name.split(separator: " ", omittingEmptySubsequences: false)
        guard let first = words.first, words.count <= 2 else { return nil }
        if first == "WAIT" {
            guard words.count == 2, words[1].allSatisfy(\.isASCII), let seconds = Int(words[1]), (1...600).contains(seconds) else { return nil }
            return [.wait(Double(seconds))]
        }
        var times = 1
        if words.count == 2 {
            guard let n = Int(words[1]), (1...50).contains(n) else { return nil }
            times = n
        }
        var parts = first.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        guard let last = parts.popLast() else { return nil }
        var modifiers = parts.compactMap(Modifier.init).filter { $0 != .altGr }
        guard modifiers.count == parts.count, Set(parts).count == parts.count else { return nil }
        if let code = codes[last] {
            return Array(repeating: .press(CGKeyCode(code), modifiers), count: times)
        }
        // A single letter, digit or symbol only makes sense together with Ctrl, Alt or Shift.
        guard !modifiers.isEmpty, last.count == 1, let c = last.lowercased().first, let stroke = Keys.map[c], !stroke.dead else { return nil }
        modifiers += stroke.modifiers.filter { !modifiers.contains($0) }
        return Array(repeating: .press(stroke.key, modifiers), count: times)
    }
}
