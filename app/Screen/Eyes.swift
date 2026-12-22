import AppKit
import ScreenCaptureKit
import Vision

/// Reads the text in a window from its picture, for apps that tell Accessibility little.
/// Only with Screen Recording allowed, which Kite never asks for. The picture stays in memory for the moment it takes.
enum Eyes {
    static func read(windowOf pid: pid_t) async -> [String] {
        guard Permissions.screen.granted,
              let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
              // Front to back. Bars and panels are windows too, hence the size.
              let window = content.windows.first(where: { $0.owningApplication?.processID == pid && $0.windowLayer == 0 && $0.frame.width > 200 && $0.frame.height > 120 })
        else { return [] }
        let filter = SCContentFilter(desktopIndependentWindow: window), config = SCStreamConfiguration()
        // Twice the points: small type misreads at 1x.
        config.width = Int(window.frame.width * 2)
        config.height = Int(window.frame.height * 2)
        config.showsCursor = false
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) else { return [] }
        let request = VNRecognizeTextRequest()   // same model as RecognizeTextRequest, but faster
        request.usesLanguageCorrection = false   // it would "correct" the very names we are after
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.map { line in
            // A picture cannot tell I from l: "getUserByld". Better not to know such a word than to type it wrong.
            line.split(separator: " ").filter { !($0.dropFirst().contains(where: \.isUppercase) && $0.contains(where: \.isLowercase) && $0.contains(where: { "Il".contains($0) })) }
                .joined(separator: " ")
        }
    }
}
