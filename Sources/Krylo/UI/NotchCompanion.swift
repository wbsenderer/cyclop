import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// What sits in the left wing of the folded notch while music plays.
enum NotchCompanion: String, CaseIterable, Identifiable {
    /// The album cover, as before.
    case cover
    /// A small penguin of our own, dancing to the glow's tempo.
    case penguin
    /// Any animated GIF the user picked.
    case gif

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cover: localized("Cover")
        case .penguin: localized("Penguin")
        case .gif: localized("GIF")
        }
    }
}

// MARK: - Penguin

/// An original penguin, drawn rather than loaded: it stays sharp at any size
/// and dances to whatever tempo the glow is set to.
///
/// Authored on a 100 × 100 canvas. On each beat it leans to the other side,
/// bobs up between beats, flaps, lifts the foot it is leaning away from, and
/// blinks now and then.
struct DancingPenguin: View {
    let isPlaying: Bool
    /// Beats per minute — the glow's speed, so the two keep time together.
    var bpm: Double = 120

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isPlaying)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                Self.draw(in: &ctx, size: size, time: time, bpm: bpm, dancing: isPlaying)
            }
        }
        .allowsHitTesting(false)
    }

    private static let bodyColor = Color(red: 0.23, green: 0.27, blue: 0.38)
    private static let cream = Color(red: 0.96, green: 0.945, blue: 0.92)
    private static let orange = Color(red: 1, green: 0.65, blue: 0.19)
    private static let blush = Color(red: 1, green: 0.56, blue: 0.66).opacity(0.65)

    private static func ellipse(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
    }

    private static func draw(
        in ctx: inout GraphicsContext,
        size: CGSize,
        time: TimeInterval,
        bpm: Double,
        dancing: Bool
    ) {
        let scale = min(size.width, size.height) / 100
        ctx.translateBy(x: (size.width - 100 * scale) / 2, y: (size.height - 100 * scale) / 2)
        ctx.scaleBy(x: scale, y: scale)

        // One full sway every two beats: left on one, right on the next.
        let phase = dancing ? time * bpm / 60 : 0.5
        let swing = sin(.pi * phase)
        let lean = 9 * swing
        let bob = -3 * abs(cos(.pi * phase))
        let flap = 10 - 24 * abs(swing)
        let step = 3 * swing

        ctx.translateBy(x: 0, y: bob)
        // Leaning from the feet, not from the middle.
        ctx.translateBy(x: 50, y: 95)
        ctx.rotate(by: .degrees(lean))
        ctx.translateBy(x: -50, y: -95)

        // Feet
        ctx.fill(ellipse(40, 93 - max(step, 0), 9, 5), with: .color(orange))
        ctx.fill(ellipse(60, 93 - max(-step, 0), 9, 5), with: .color(orange))

        // Flippers, hinged at the shoulder
        var left = ctx
        left.translateBy(x: 27, y: 46)
        left.rotate(by: .degrees(20 + flap))
        left.translateBy(x: -27, y: -46)
        left.fill(ellipse(23, 60, 7, 18), with: .color(bodyColor))
        var right = ctx
        right.translateBy(x: 73, y: 46)
        right.rotate(by: .degrees(-20 - flap))
        right.translateBy(x: -73, y: -46)
        right.fill(ellipse(77, 60, 7, 18), with: .color(bodyColor))

        // Body, belly, face
        ctx.fill(ellipse(50, 56, 30, 38), with: .color(bodyColor))
        ctx.fill(ellipse(50, 64, 20, 28), with: .color(cream))
        ctx.fill(ellipse(50, 41, 21, 15), with: .color(cream))

        // Eyes — shut for a moment every few seconds
        let blinking = time.truncatingRemainder(dividingBy: 3.7) < 0.13
        let ink = Color(white: 0.07)
        if blinking {
            ctx.fill(Path(CGRect(x: 37.8, y: 37.2, width: 8.4, height: 1.8)), with: .color(ink))
            ctx.fill(Path(CGRect(x: 53.8, y: 37.2, width: 8.4, height: 1.8)), with: .color(ink))
        } else {
            ctx.fill(ellipse(42, 38, 4.2, 4.2), with: .color(ink))
            ctx.fill(ellipse(58, 38, 4.2, 4.2), with: .color(ink))
            ctx.fill(ellipse(43.4, 36.6, 1.4, 1.4), with: .color(.white))
            ctx.fill(ellipse(59.4, 36.6, 1.4, 1.4), with: .color(.white))
        }

        // Cheeks and beak
        ctx.fill(ellipse(36, 47, 3.2, 3.2), with: .color(blush))
        ctx.fill(ellipse(64, 47, 3.2, 3.2), with: .color(blush))
        var beak = Path()
        beak.move(to: CGPoint(x: 44.5, y: 45))
        beak.addLine(to: CGPoint(x: 55.5, y: 45))
        beak.addLine(to: CGPoint(x: 50, y: 52))
        beak.closeSubpath()
        ctx.fill(beak, with: .color(orange))
    }
}

// MARK: - GIF

/// The user's GIF, copied next to `config.json` so it survives the original
/// being moved. Stored under a new name each time, so the view can tell a new
/// pick from the old one by its address alone.
@MainActor
enum NotchGIF {
    private static let prefix = "notch-"

    static var file: URL? {
        let name = ConfigStore.shared.notchGIF
        guard !name.isEmpty else { return nil }
        let url = Support.file(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.gif]
        panel.message = localized("Choose an animated GIF for the notch")
        NSApp.activate()
        guard panel.runModal() == .OK, let source = panel.url, NSImage(contentsOf: source) != nil else { return }

        let fm = FileManager.default
        let target = Support.file("\(prefix)\(Int(Date().timeIntervalSince1970)).gif")
        do {
            try fm.copyItem(at: source, to: target)
        } catch {
            NSLog("Krylo: cannot copy the notch GIF: \(error.localizedDescription)")
            return
        }
        // The previous pick, if any, is not needed once the new one is in place.
        if let old = file, old != target { try? fm.removeItem(at: old) }
        ConfigStore.shared.notchGIF = target.lastPathComponent
        ConfigStore.shared.notchCompanion = NotchCompanion.gif.rawValue
    }
}

/// `NSImageView` plays GIFs on its own; SwiftUI's `Image` shows only the first
/// frame.
struct AnimatedGIF: NSViewRepresentable {
    let url: URL
    var cornerRadius: CGFloat = 5

    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        view.animates = true
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.masksToBounds = true
        view.image = NSImage(contentsOf: url)
        context.coordinator.url = url
        return view
    }

    func updateNSView(_ view: NSImageView, context: Context) {
        guard context.coordinator.url != url else { return }
        context.coordinator.url = url
        view.image = NSImage(contentsOf: url)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var url: URL?
    }
}
