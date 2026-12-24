// Reads text from the screen with the recognition built into macOS. Nothing leaves this Mac.
import AppKit
import ScreenCaptureKit
import Vision

enum Screen {
    /// macOS asks once, and lets the app read the screen after it has been opened again.
    static var allowed: Bool { CGPreflightScreenCaptureAccess() }
    static func ask() { CGRequestScreenCaptureAccess() }

    /// The text in an image, row by row from top to bottom.
    static func text(in image: CGImage) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false   // it would "correct" commands
        request.recognitionLanguages = ["en-US"]
        try? VNImageRequestHandler(cgImage: image).perform([request])
        let pieces = (request.results ?? []).compactMap { piece in
            piece.topCandidates(1).first.map { (text: $0.string, box: piece.boundingBox) }
        }.sorted { $0.box.midY > $1.box.midY }

        // Pieces at the same height belong to one row; wide gaps between them become spaces.
        var rows: [[(text: String, box: CGRect)]] = []
        for piece in pieces {
            if let first = rows.last?.first, abs(first.box.midY - piece.box.midY) < min(first.box.height, piece.box.height) / 2 {
                rows[rows.count - 1].append(piece)
            } else { rows.append([piece]) }
        }
        return rows.map { row in
            var line = "", end: CGFloat?
            for piece in row.sorted(by: { $0.box.minX < $1.box.minX }) {
                let letter = piece.box.width / CGFloat(max(1, piece.text.count))
                if let end { line += String(repeating: " ", count: max(1, min(40, Int(((piece.box.minX - end) / letter).rounded())))) }
                line += piece.text
                end = piece.box.maxX
            }
            return line
        }
    }

    /// The same picture in another size. Recognition makes different mistakes in it, which gives a second opinion.
    static func resized(_ image: CGImage, by factor: CGFloat) -> CGImage? {
        let width = Int(CGFloat(image.width) * factor), height = Int(CGFloat(image.height) * factor)
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        context?.interpolationQuality = .high
        context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context?.makeImage()
    }

    /// The first recognition after installing can take a long time, so it's done ahead of time.
    static func warmUp() {
        let context = CGContext(data: nil, width: 200, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        if let image = context?.makeImage() { _ = text(in: image) }
    }

    /// A picture of one window, also when something else covers it. Waits, so not for the main thread.
    static func picture(ofWindow number: Int) -> CGImage? {
        let done = DispatchSemaphore(value: 0)
        var picture: CGImage?
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { content, _ in
            guard let window = content?.windows.first(where: { $0.windowID == CGWindowID(number) }) else { done.signal(); return }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let settings = SCStreamConfiguration()
            settings.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
            settings.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
            settings.showsCursor = false
            SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings) { image, _ in
                picture = image
                done.signal()
            }
        }
        _ = done.wait(timeout: .now() + 3)
        return picture
    }

    /// Lets the user drag a box around something on the screen. Returns nil if they cancel. Not for the main thread.
    static func selectedPicture() -> CGImage? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: file) }
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        tool.arguments = ["-i", "-x", "-o", file.path]
        guard (try? tool.run()) != nil else { return nil }
        tool.waitUntilExit()
        guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}
