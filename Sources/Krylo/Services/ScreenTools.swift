import AppKit
import CoreImage.CIFilterBuiltins
import Vision

/// The small tools on the Utilities tab: text from a piece of the screen, the
/// colour of a pixel, a QR code of whatever is on the clipboard.
///
/// Each leaves its answer on the clipboard — that is where it is going next
/// anyway — and keeps a short note of it for the pane to show.
@MainActor
final class ScreenTools: ObservableObject {
    enum Tool { case text, color, qr }

    /// What the last use of each tool produced, for the pane.
    @Published private(set) var textResult: String?
    @Published private(set) var colorResult: (hex: String, color: NSColor)?
    @Published private(set) var busy: Tool?
    /// Shown full-pane while set. `isLink` when the code opens the copied
    /// address itself rather than the copy page.
    @Published private(set) var qr: (image: NSImage, text: String, isLink: Bool)?
    /// Why the last attempt did not produce anything, keyed by tool.
    @Published private(set) var problem: (tool: Tool, message: String)?

    private var sampler: NSColorSampler?
    /// Held while the selection is on screen.
    private var capture: Process?

    // MARK: - Text from screen

    /// Lets the user drag over part of the screen with the system's own
    /// selection, then reads the text off that picture on this Mac — Vision,
    /// no network — and puts it on the clipboard.
    ///
    /// The capture goes to a temporary file, not to the clipboard: a picture on
    /// the clipboard would be picked up by the screenshot shelf and kept.
    func captureText() {
        guard busy == nil else { return }
        busy = .text
        problem = nil
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("cyclop-ocr-\(UUID().uuidString).png")

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        // -i interactive selection, -x no shutter sound.
        task.arguments = ["-i", "-x", file.path]
        task.terminationHandler = { @Sendable [weak self] _ in
            let owner = self
            Task.detached(priority: .userInitiated) {
                let text = ScreenTools.recognize(file)
                try? FileManager.default.removeItem(at: file)
                await owner?.finishText(text)
            }
        }
        do {
            try task.run()
            capture = task
        } catch {
            busy = nil
            problem = (.text, localized("Could not start the screen selection"))
        }
    }

    private func finishText(_ text: String?) {
        busy = nil
        capture = nil
        guard let text else { return } // Escape pressed: nothing was selected.
        guard !text.isEmpty else {
            problem = (.text, localized("No text found in that area"))
            return
        }
        copy(text)
        textResult = text
    }

    /// nil when there is no picture (the selection was cancelled); empty when
    /// there was one but nothing in it read as text.
    nonisolated private static func recognize(_ file: URL) -> String? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        // Whichever of these this Mac's Vision knows; asking for one it does
        // not would fail the whole request.
        let wanted = ["uk-UA", "ru-RU", "en-US"]
        let supported = (try? request.supportedRecognitionLanguages()) ?? ["en-US"]
        request.recognitionLanguages = wanted.filter(supported.contains)

        let handler = VNImageRequestHandler(url: file)
        do {
            try handler.perform([request])
        } catch {
            return ""
        }
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: "\n")
    }

    // MARK: - Colour picker

    /// The system magnifier; a click anywhere on screen picks that pixel.
    func pickColor() {
        guard busy == nil else { return }
        busy = .color
        problem = nil
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { [weak self] picked in
            // Reduced to plain numbers before leaving this closure, so nothing
            // but values crosses over to the main actor.
            let rgb = picked?.usingColorSpace(.sRGB).map {
                (Double($0.redComponent), Double($0.greenComponent), Double($0.blueComponent))
            }
            let owner = self
            Task { @MainActor in owner?.finishColor(rgb) }
        }
    }

    private func finishColor(_ rgb: (Double, Double, Double)?) {
        busy = nil
        sampler = nil
        guard let rgb else { return } // Escape: nothing picked.
        let (r, g, b) = rgb
        let hex = String(
            format: "#%02X%02X%02X",
            Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded())
        )
        copy(hex)
        colorResult = (hex, NSColor(srgbRed: r, green: g, blue: b, alpha: 1))
    }

    // MARK: - QR

    /// A QR code of the text on the clipboard, big enough to scan from the
    /// screen with a phone.
    func showQR() {
        problem = nil
        guard let text = NSPasteboard.general.string(forType: .string)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty
        else {
            problem = (.qr, localized("Copy a link or some text first"))
            return
        }
        let isLink = Self.isLink(text)
        let payload = isLink ? text : Self.copyPageURL(for: text)
        // Past this a code still forms, but has so many modules that a phone
        // camera at arm's length cannot resolve them.
        guard payload.utf8.count <= 1200, let image = Self.qrImage(for: payload) else {
            problem = (.qr, localized("Too long for a QR code"))
            return
        }
        qr = (image, text, isLink)
    }

    /// A phone camera knows what to do with an address — open it — and with
    /// nothing else: plain text in a code only offers a web search for it. So
    /// a link goes in as it is, and anything else goes to a one-page site
    /// with a Copy button.
    ///
    /// The text rides in the fragment, after `#`, which a browser never sends
    /// to the server: the page is a static file on GitHub Pages and reads the
    /// text out of its own address on the phone.
    nonisolated static let copyPage = "https://wbsenderer.github.io/krylo/"

    nonisolated private static func isLink(_ text: String) -> Bool {
        guard !text.contains(where: \.isWhitespace),
              let url = URL(string: text),
              let scheme = url.scheme?.lowercased()
        else { return false }
        return ["http", "https", "mailto", "tel", "sms", "facetime"].contains(scheme)
    }

    nonisolated private static func copyPageURL(for text: String) -> String {
        let base64url = Data(text.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return copyPage + "#" + base64url
    }

    func closeQR() {
        qr = nil
    }

    private static func qrImage(for text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        // Scaled by whole pixels so every module stays a crisp square.
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        guard let cg = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    // MARK: -

    private func copy(_ text: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
    }
}
