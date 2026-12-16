// Draws the app icon as a PNG.
// Usage: swift make_icon.swift out.png            macOS style (margin + soft shadow)
//        swift make_icon.swift out.png --windows  Windows style (fills the canvas, no shadow)
import AppKit

let windows = CommandLine.arguments.contains("--windows")
let size: CGFloat = 1024
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()

let inset: CGFloat = windows ? 24 : 100
let radius: CGFloat = windows ? 200 : 185
let rect = NSRect(x: inset, y: inset, width: size - 2*inset, height: size - 2*inset)
let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

if !windows {
    // Soft drop shadow, as macOS icons have.
    let sh = NSShadow()
    sh.shadowColor = NSColor.black.withAlphaComponent(0.3)
    sh.shadowBlurRadius = 30
    sh.shadowOffset = NSSize(width: 0, height: -12)
    sh.set()
    NSColor(red: 0.2, green: 0.45, blue: 0.97, alpha: 1).setFill()
    path.fill()
    NSShadow().set()
}
NSGradient(colors: [NSColor(red: 0.36, green: 0.30, blue: 0.95, alpha: 1),
                    NSColor(red: 0.10, green: 0.55, blue: 1.0, alpha: 1)])!.draw(in: path, angle: -60)

let symbolSize: CGFloat = windows ? 520 : 430
let cfg = NSImage.SymbolConfiguration(pointSize: symbolSize, weight: .semibold).applying(.init(paletteColors: [.white]))
if let sym = NSImage(systemSymbolName: "keyboard.fill", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
    let s = sym.size
    sym.draw(in: NSRect(x: (size - s.width)/2, y: (size - s.height)/2 - 10, width: s.width, height: s.height))
}
img.unlockFocus()

let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
