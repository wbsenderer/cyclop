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
    static let defaultSymbol = "eye.fill"

    /// Offered in Settings, the original first.
    static let symbols = [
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
        let name = isCustom ? defaultSymbol : current
        let symbol = NSImage(systemSymbolName: name, accessibilityDescription: "Cyclop")
            ?? NSImage(systemSymbolName: defaultSymbol, accessibilityDescription: "Cyclop")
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
        source.accessibilityDescription = "Cyclop"
        return source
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
