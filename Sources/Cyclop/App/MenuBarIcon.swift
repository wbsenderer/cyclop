import AppKit
import UniformTypeIdentifiers

/// The picture in the menu bar: one of a few SF Symbols, or a file the user
/// picked.
///
/// Stored in `config.json` as `menuBarIcon`: either a symbol name, or
/// `file:<name>` for a picture copied into the support folder. The copy is
/// kept so the icon survives the original being moved or deleted.
@MainActor
enum MenuBarIcon {
    /// The app's own mark, drawn here rather than taken from SF Symbols — the
    /// one choice no other app in the menu bar has.
    static let feather = "krylo.feather"
    /// What a symbol name macOS does not know falls back to.
    static let defaultSymbol = "eye.fill"

    /// Offered in Settings, the app's own mark first.
    static let symbols = [
        feather,
        "eye.fill",
        "sparkles",
        "rectangle.topthird.inset.filled",
        "music.note",
        "circle.hexagongrid.fill",
        "moon.stars.fill",
        "bolt.fill",
    ]

    private static let filePrefix = "file:"
    private static let customBaseName = "menubar-icon"

    /// Side of the box a custom picture is fitted into, in points — the size
    /// of a symbol in the menu bar.
    private static let side: CGFloat = 18

    static var current: String { ConfigStore.shared.menuBarIcon }

    static var isCustom: Bool { current.hasPrefix(filePrefix) }

    /// The copied picture, if one was ever chosen. Still there after switching
    /// back to a symbol, so it can be picked again without the file dialog.
    static var customFile: URL? {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: Support.folder,
            includingPropertiesForKeys: nil
        )) ?? []
        return files.first { $0.deletingPathExtension().lastPathComponent == customBaseName }
    }

    /// What the status item shows right now.
    static func image() -> NSImage {
        if isCustom, let url = customFile, let picture = customImage(at: url) {
            return picture
        }
        if current == feather { return featherImage() }
        let name = isCustom ? defaultSymbol : current
        let symbol = NSImage(systemSymbolName: name, accessibilityDescription: "Krylo")
            ?? NSImage(systemSymbolName: defaultSymbol, accessibilityDescription: "Krylo")
            ?? NSImage()
        symbol.isTemplate = true
        return symbol
    }

    /// A picture shrunk to fit the menu bar.
    ///
    /// One with transparency is treated as a silhouette (`isTemplate`), so
    /// macOS paints it white or black like every other icon up there. One
    /// without — a photo, a screenshot — keeps its colours: as a template it
    /// would come out a solid square.
    static func customImage(at url: URL) -> NSImage? {
        guard let source = NSImage(contentsOf: url), source.size.width > 0, source.size.height > 0 else {
            return nil
        }
        let scale = min(side / source.size.width, side / source.size.height)
        let size = NSSize(width: source.size.width * scale, height: source.size.height * scale)
        let hasAlpha = source.representations.contains { $0.hasAlpha }
            || url.pathExtension.lowercased() == "svg"
            || url.pathExtension.lowercased() == "pdf"
        // `size` is the size it is drawn at, not its pixels: a 512-pixel PNG
        // set to 18 points is rendered down, crisp on Retina.
        source.size = size
        source.isTemplate = hasAlpha
        source.accessibilityDescription = "Krylo"
        return source
    }

    /// The feather from the app icon as a menu bar glyph: one solid vane with
    /// the shaft and two splits cut out of it, so it stays legible at 18 pt and
    /// takes the menu bar's own colour like every other template icon.
    ///
    /// Authored on the app icon's 1024 canvas — the same curves — and scaled
    /// down here, so the two never drift apart.
    static func featherImage() -> NSImage {
        let side: CGFloat = 18
        // Drawn once into a bitmap at three times the point size — sharp on
        // any display — rather than through a drawing handler, whose closure
        // AppKit may call from a thread of its own choosing.
        let pixels = Int(side * 3)
        guard let ctx = CGContext(
            data: nil,
            width: pixels,
            height: pixels,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return NSImage() }

        // Top-left origin, like the SVG the curves come from.
        ctx.translateBy(x: 0, y: CGFloat(pixels))
        ctx.scaleBy(x: 1, y: -1)
        // The feather spans 300…740 across and 250…840 down on that canvas.
        let size = CGFloat(pixels)
        let scale = (size - 4) / 590
        ctx.translateBy(
            x: (size - 440 * scale) / 2 - 300 * scale,
            y: (size - 590 * scale) / 2 - 250 * scale
        )
        ctx.scaleBy(x: scale, y: scale)

        let vane = CGMutablePath()
        vane.move(to: CGPoint(x: 330, y: 790))
        vane.addCurve(to: CGPoint(x: 720, y: 260), control1: CGPoint(x: 330, y: 600), control2: CGPoint(x: 470, y: 400))
        vane.addCurve(to: CGPoint(x: 330, y: 790), control1: CGPoint(x: 735, y: 420), control2: CGPoint(x: 640, y: 620))
        vane.closeSubpath()
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.addPath(vane)
        ctx.fillPath()

        // A quill reaching past the vane, drawn before the cuts.
        let quill = CGMutablePath()
        quill.move(to: CGPoint(x: 300, y: 830))
        quill.addLine(to: CGPoint(x: 345, y: 745))
        ctx.setStrokeColor(CGColor(gray: 0, alpha: 1))
        ctx.setLineCap(.round)
        ctx.setLineWidth(42)
        ctx.addPath(quill)
        ctx.strokePath()

        // Shaft and splits, cut out rather than drawn on.
        ctx.setBlendMode(.clear)
        let shaft = CGMutablePath()
        shaft.move(to: CGPoint(x: 345, y: 745))
        shaft.addCurve(to: CGPoint(x: 720, y: 260), control1: CGPoint(x: 410, y: 640), control2: CGPoint(x: 500, y: 500))
        ctx.setLineWidth(30)
        ctx.addPath(shaft)
        ctx.strokePath()
        let splits = CGMutablePath()
        splits.move(to: CGPoint(x: 610, y: 420))
        splits.addLine(to: CGPoint(x: 740, y: 362))
        splits.move(to: CGPoint(x: 545, y: 525))
        splits.addLine(to: CGPoint(x: 690, y: 485))
        ctx.setLineWidth(26)
        ctx.addPath(splits)
        ctx.strokePath()

        guard let cg = ctx.makeImage() else { return NSImage() }
        let image = NSImage(cgImage: cg, size: NSSize(width: side, height: side))
        image.isTemplate = true
        image.accessibilityDescription = "Krylo"
        return image
    }

    static func select(symbol: String) {
        ConfigStore.shared.menuBarIcon = symbol
        apply()
    }

    /// Back to the picture chosen before, without asking for it again.
    static func selectCustom() {
        guard let file = customFile else { return chooseCustom() }
        ConfigStore.shared.menuBarIcon = filePrefix + file.lastPathComponent
        apply()
    }

    /// Asks for a picture, copies it next to `config.json` and puts it up.
    static func chooseCustom() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff, .pdf, .svg, .gif, .bmp]
        panel.message = localized("Choose a picture for the menu bar. A silhouette on a transparent background looks best.")
        // The panel lives in a window that never activates the app; without
        // this the dialog would open behind whatever is in front.
        NSApp.activate()
        guard panel.runModal() == .OK, let source = panel.url else { return }
        guard customImage(at: source) != nil else {
            NSLog("Cyclop: \(source.lastPathComponent) is not a picture macOS can read")
            return
        }

        let fm = FileManager.default
        if let old = customFile { try? fm.removeItem(at: old) }
        let ext = source.pathExtension.isEmpty ? "png" : source.pathExtension.lowercased()
        let target = Support.file("\(customBaseName).\(ext)")
        do {
            try fm.copyItem(at: source, to: target)
        } catch {
            NSLog("Cyclop: cannot copy the menu bar icon: \(error.localizedDescription)")
            return
        }
        ConfigStore.shared.menuBarIcon = filePrefix + target.lastPathComponent
        apply()
    }

    /// Puts the current choice into the status item.
    static func apply() {
        (NSApp.delegate as? AppDelegate)?.refreshMenuBarIcon()
    }
}
