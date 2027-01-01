import AppKit
let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
typealias Set = @convention(c) (Bool) -> Void
if let f = dlsym(h, "SLSSetAppearanceThemeLegacy") { unsafeBitCast(f, to: Set.self)(true) }
sleep(1)
print("reduce transparency:", NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
do { try NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: CommandLine.arguments[1]), for: NSScreen.main!); print("wallpaper set") } catch { print(error) }
sleep(3)
