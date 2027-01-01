import AppKit
import IOKit.hidsystem
let a = CommandLine.arguments
func attr(_ e: AXUIElement, _ n: String) -> AnyObject? { var v: AnyObject?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
func root() -> AXUIElement { for _ in 0..<50 { if let p = NSRunningApplication.runningApplications(withBundleIdentifier: "local.kvmtyper").first { return AXUIElementCreateApplication(p.processIdentifier) }; usleep(200_000) }; print("!! app not running"); exit(1) }
func walk(_ e: AXUIElement, _ f: (AXUIElement) -> Void) { if attr(e, "AXRole") as? String == "AXMenuBar" { return }; f(e); for c in (attr(e, "AXChildren") as? [AXUIElement]) ?? [] { walk(c, f) } }
func label(_ e: AXUIElement) -> String { ["AXTitle", "AXDescription", "AXValue"].compactMap { attr(e, $0) as? String }.filter { !$0.isEmpty }.joined(separator: "/") }
func windows(_ f: (AXUIElement) -> Void) { for w in (attr(root(), "AXWindows") as? [AXUIElement]) ?? [] { walk(w, f) } }
func post(_ k: CGKeyCode) { for d in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: k, keyDown: d)!; e.flags = []; e.post(tap: .cghidEventTap); usleep(30_000) } }
switch a[1] {
case "trusted": print("driver trusted:", AXIsProcessTrusted(), "can post:", CGPreflightPostEventAccess())
case "clickon":
    var hit: CGPoint?
    walk(root()) { e in
        guard hit == nil, ["AXButton", "AXCheckBox", "AXMenuButton", "AXPopUpButton", "AXMenuItem"].contains(attr(e, "AXRole") as? String ?? "") else { return }
        let l = label(e); guard l.hasPrefix(a[2]) || l.contains("/" + a[2]) else { return }
        var p = CGPoint.zero, z = CGSize.zero
        guard let pv = attr(e, "AXPosition"), let zv = attr(e, "AXSize") else { return }
        AXValueGetValue(pv as! AXValue, .cgPoint, &p); AXValueGetValue(zv as! AXValue, .cgSize, &z)
        if z.width > 1 && p.y > 40 { hit = CGPoint(x: p.x + z.width / 2, y: p.y + z.height / 2) }
    }
    guard let at = hit else { print("!! not found", a[2]); break }
    for t in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: at, mouseButton: .left)!.post(tap: .cghidEventTap); usleep(60_000) }
case "write":
    for c in a[2].utf16 { for d in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: d)!; e.flags = []; var u = [c]; e.keyboardSetUnicodeString(stringLength: 1, unicodeString: &u); e.post(tap: .cghidEventTap); usleep(15_000) } }
case "cmdreturn":
    let e = CGEvent(keyboardEventSource: nil, virtualKey: 55, keyDown: true)!; e.flags = .maskCommand; e.post(tap: .cghidEventTap); usleep(40_000)
    for d in [true, false] { let r = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: d)!; r.flags = .maskCommand; r.post(tap: .cghidEventTap); usleep(40_000) }
    let u = CGEvent(keyboardEventSource: nil, virtualKey: 55, keyDown: false)!; u.flags = []; u.post(tap: .cghidEventTap)
case "all": windows { print(attr($0, "AXRole") as? String ?? "", label($0).replacingOccurrences(of: "\n", with: "\\n")) }
case "drag":
    let n = a[2...5].map { Double($0)! }
    func m(_ t: CGEventType, _ x: Double, _ y: Double) { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: .left)!.post(tap: .cghidEventTap); usleep(40_000) }
    m(.mouseMoved, n[0], n[1]); m(.leftMouseDown, n[0], n[1]); for i in 1...12 { m(.leftMouseDragged, n[0] + (n[2] - n[0]) * Double(i) / 12, n[1] + (n[3] - n[1]) * Double(i) / 12) }; usleep(200_000); m(.leftMouseUp, n[2], n[3])
case "quick":
    var fl: CGEventFlags = []
    for (k, m) in [(59, CGEventFlags.maskControl), (58, .maskAlternate), (55, .maskCommand)] { fl.insert(m); let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(k), keyDown: true)!; e.flags = fl; e.post(tap: .cghidEventTap); usleep(30_000) }
    for d in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: d)!; e.flags = fl; e.post(tap: .cghidEventTap); usleep(40_000) }
    for (k, m) in [(55, CGEventFlags.maskCommand), (58, .maskAlternate), (59, .maskControl)] { fl.remove(m); let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(k), keyDown: false)!; e.flags = fl; e.post(tap: .cghidEventTap); usleep(30_000) }
case "diag":
    var v: AnyObject?
    let r = root()
    for n in ["AXRole", "AXWindows", "AXChildren", "AXFocusedWindow"] { let t = Date(); let e = AXUIElementCopyAttributeValue(r, n as CFString, &v); print("     \(n): error \(e.rawValue), \((v as? [AnyObject])?.count ?? -1) items, \(Int(Date().timeIntervalSince(t) * 1000)) ms") }
case "press":
    var hit = false
    windows { e in if !hit, ["AXButton", "AXCheckBox"].contains(attr(e, "AXRole") as? String ?? ""), label(e).hasPrefix(a[2]) || label(e).contains("/" + a[2]) { hit = true; AXUIElementPerformAction(e, "AXPress" as CFString) } }
    if !hit { print("!! no button", a[2]) }
case "texts":
    var out: [String] = []
    windows { e in if ["AXStaticText", "AXButton"].contains(attr(e, "AXRole") as? String ?? "") { let l = label(e); if !l.isEmpty && !out.contains(l) { out.append(l) } } }
    print(out.joined(separator: " | "))
case "hold":
    let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(a[2])!, keyDown: true)!; e.flags = .maskCommand; e.post(tap: .cghidEventTap)
    Thread.sleep(forTimeInterval: Double(a[3])!)
    let u = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(a[2])!, keyDown: false)!; u.flags = []; u.post(tap: .cghidEventTap)
case "key": post(CGKeyCode(a[2])!)
case "caps":
    var c: io_connect_t = 0
    IOServiceOpen(IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass)), mach_task_self_, UInt32(kIOHIDParamConnectType), &c)
    print("caps set", IOHIDSetModifierLockState(c, Int32(kIOHIDCapsLockState), a[2] == "on"))
case "click":
    let at = CGPoint(x: Double(a[2])!, y: Double(a[3])!)
    for t in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: at, mouseButton: .left)!.post(tap: .cghidEventTap); usleep(40_000) }
case "textedit":
    if let p = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").first { walk(AXUIElementCreateApplication(p.processIdentifier)) { if attr($0, "AXRole") as? String == "AXTextArea" { print("'" + (attr($0, "AXValue") as? String ?? "") + "'") } } }
case "front": print("front:", NSWorkspace.shared.frontmostApplication?.localizedName ?? "-")
default: break
}
