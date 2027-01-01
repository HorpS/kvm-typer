import CoreGraphics
for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], 0) as! [[String: Any]] where w["kCGWindowOwnerName"] as? String == "KVM Typer" && w["kCGWindowLayer"] as? Int == 0 { print(w["kCGWindowNumber"]!, w["kCGWindowBounds"]!); break }
