import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// What sits in the left wing of the folded notch while music plays.
enum NotchCompanion: String, CaseIterable, Identifiable {
    /// The album cover, as before.
    case cover
    /// A small penguin of our own, flat, dancing to the glow's tempo.
    case penguin
    /// The same penguin, shaded like a 3D toy.
    case penguin3D = "penguin3d"
    /// Any animated GIF the user picked.
    case gif

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cover: localized("Cover")
        case .penguin: localized("Penguin")
        case .penguin3D: localized("Penguin 3D")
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
    enum Look {
        /// Flat colours, the first version.
        case flat
        /// Gradients, highlights and a shadow on the floor.
        case shaded
    }

    var look: Look = .shaded
    let isPlaying: Bool
    /// Beats per minute — the glow's speed, so the two keep time together.
    var bpm: Double = 120

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isPlaying)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                switch look {
                case .flat:
                    Self.drawFlat(in: &ctx, size: size, time: time, bpm: bpm, dancing: isPlaying)
                case .shaded:
                    Self.draw(in: &ctx, size: size, time: time, bpm: bpm, dancing: isPlaying)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private static func ellipse(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
    }

    /// A radial gradient placed the way SVG's `objectBoundingBox` places one:
    /// centre and radius as fractions of the shape it paints.
    private static func lit(
        _ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat,
        light: CGPoint, radius: CGFloat, _ stops: [Gradient.Stop]
    ) -> GraphicsContext.Shading {
        let box = CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)
        return .radialGradient(
            Gradient(stops: stops),
            center: CGPoint(x: box.minX + light.x * box.width, y: box.minY + light.y * box.height),
            startRadius: 0,
            endRadius: radius * max(box.width, box.height)
        )
    }

    private static func rgb(_ hex: UInt32, _ opacity: Double = 1) -> Color {
        Color(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        ).opacity(opacity)
    }

    // Lit from the top left, the way a toy on a shelf is.
    private static let bodyStops: [Gradient.Stop] = [
        .init(color: rgb(0x7D8BB0), location: 0),
        .init(color: rgb(0x3A4462), location: 0.45),
        .init(color: rgb(0x141927), location: 1),
    ]
    private static let bellyStops: [Gradient.Stop] = [
        .init(color: .white, location: 0),
        .init(color: rgb(0xECE7DD), location: 0.55),
        .init(color: rgb(0xB3AB9E), location: 1),
    ]
    private static let flipperStops: [Gradient.Stop] = [
        .init(color: rgb(0x5A6788), location: 0),
        .init(color: rgb(0x151A28), location: 1),
    ]
    private static let footStops: [Gradient.Stop] = [
        .init(color: rgb(0xFFC35E), location: 0),
        .init(color: rgb(0xD8690C), location: 1),
    ]
    private static let eyeStops: [Gradient.Stop] = [
        .init(color: rgb(0x3A3F52), location: 0),
        .init(color: rgb(0x05060A), location: 1),
    ]
    private static let blushStops: [Gradient.Stop] = [
        .init(color: rgb(0xFF8FA8, 0.8), location: 0),
        .init(color: rgb(0xFF8FA8, 0), location: 1),
    ]
    private static let shadowStops: [Gradient.Stop] = [
        .init(color: .black.opacity(0.55), location: 0),
        .init(color: .black.opacity(0), location: 1),
    ]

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

        // The shadow stays on the floor and shrinks as the body rises.
        let shadowWidth = 28 - abs(bob)
        ctx.fill(
            ellipse(50, 96, shadowWidth, 4.5),
            with: lit(50, 96, shadowWidth, 4.5, light: CGPoint(x: 0.5, y: 0.5), radius: 0.5, shadowStops)
        )

        ctx.translateBy(x: 0, y: bob)
        // Leaning from the feet, not from the middle.
        ctx.translateBy(x: 50, y: 95)
        ctx.rotate(by: .degrees(lean))
        ctx.translateBy(x: -50, y: -95)

        // Feet
        let leftFootY = 93 - max(step, 0)
        let rightFootY = 93 - max(-step, 0)
        ctx.fill(ellipse(40, leftFootY, 9.5, 5),
                 with: lit(40, leftFootY, 9.5, 5, light: CGPoint(x: 0.4, y: 0.3), radius: 0.8, footStops))
        ctx.fill(ellipse(60, rightFootY, 9.5, 5),
                 with: lit(60, rightFootY, 9.5, 5, light: CGPoint(x: 0.4, y: 0.3), radius: 0.8, footStops))

        // Flippers, hinged at the shoulder
        var left = ctx
        left.translateBy(x: 27, y: 46)
        left.rotate(by: .degrees(20 + flap))
        left.translateBy(x: -27, y: -46)
        left.fill(ellipse(23, 60, 7.5, 18),
                  with: lit(23, 60, 7.5, 18, light: CGPoint(x: 0.3, y: 0.2), radius: 1, flipperStops))
        var right = ctx
        right.translateBy(x: 73, y: 46)
        right.rotate(by: .degrees(-20 - flap))
        right.translateBy(x: -73, y: -46)
        right.fill(ellipse(77, 60, 7.5, 18),
                   with: lit(77, 60, 7.5, 18, light: CGPoint(x: 0.3, y: 0.2), radius: 1, flipperStops))

        // Body, belly, face
        ctx.fill(ellipse(50, 56, 30, 38),
                 with: lit(50, 56, 30, 38, light: CGPoint(x: 0.36, y: 0.26), radius: 0.85, bodyStops))
        ctx.fill(ellipse(50, 64, 20, 28),
                 with: lit(50, 64, 20, 28, light: CGPoint(x: 0.40, y: 0.30), radius: 0.80, bellyStops))
        ctx.fill(ellipse(50, 41, 21, 15),
                 with: lit(50, 41, 21, 15, light: CGPoint(x: 0.40, y: 0.30), radius: 0.80, bellyStops))

        // A soft gloss on the crown
        var gloss = ctx
        gloss.translateBy(x: 40, y: 22)
        gloss.rotate(by: .degrees(-25))
        gloss.fill(ellipse(0, 0, 9, 5), with: .color(.white.opacity(0.14)))

        // Eyes — shut for a moment every few seconds
        let blinking = time.truncatingRemainder(dividingBy: 3.7) < 0.13
        if blinking {
            let ink = rgb(0x05060A)
            ctx.fill(Path(roundedRect: CGRect(x: 37, y: 37.2, width: 10, height: 2), cornerRadius: 1), with: .color(ink))
            ctx.fill(Path(roundedRect: CGRect(x: 53, y: 37.2, width: 10, height: 2), cornerRadius: 1), with: .color(ink))
        } else {
            for x in [42.0, 58.0] {
                ctx.fill(ellipse(x, 38, 5, 5),
                         with: lit(x, 38, 5, 5, light: CGPoint(x: 0.4, y: 0.35), radius: 0.7, eyeStops))
                ctx.fill(ellipse(x + 1.6, 36.2, 1.9, 1.9), with: .color(.white))
                ctx.fill(ellipse(x - 1.4, 40, 0.9, 0.9), with: .color(.white.opacity(0.7)))
            }
        }

        // Cheeks
        for x in [35.5, 64.5] {
            ctx.fill(ellipse(x, 47.5, 4.5, 4.5),
                     with: lit(x, 47.5, 4.5, 4.5, light: CGPoint(x: 0.5, y: 0.5), radius: 0.5, blushStops))
        }

        // Beak, rounded, with a glint
        var beak = Path()
        beak.move(to: CGPoint(x: 44, y: 45))
        beak.addQuadCurve(to: CGPoint(x: 56, y: 45), control: CGPoint(x: 50, y: 43.5))
        beak.addQuadCurve(to: CGPoint(x: 50, y: 52.5), control: CGPoint(x: 53, y: 50.5))
        beak.addQuadCurve(to: CGPoint(x: 44, y: 45), control: CGPoint(x: 47, y: 50.5))
        beak.closeSubpath()
        ctx.fill(beak, with: .linearGradient(
            Gradient(colors: [rgb(0xFFC964), rgb(0xEC7F14)]),
            startPoint: CGPoint(x: 50, y: 43.5),
            endPoint: CGPoint(x: 50, y: 52.5)
        ))
        ctx.fill(ellipse(48.3, 45.6, 2, 0.9), with: .color(.white.opacity(0.55)))
    }

    // MARK: Flat

    private static let flatBody = Color(red: 0.23, green: 0.27, blue: 0.38)
    private static let flatCream = Color(red: 0.96, green: 0.945, blue: 0.92)
    private static let flatOrange = Color(red: 1, green: 0.65, blue: 0.19)
    private static let flatBlush = Color(red: 1, green: 0.56, blue: 0.66).opacity(0.65)

        private static func drawFlat(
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
        ctx.fill(ellipse(40, 93 - max(step, 0), 9, 5), with: .color(flatOrange))
        ctx.fill(ellipse(60, 93 - max(-step, 0), 9, 5), with: .color(flatOrange))

        // Flippers, hinged at the shoulder
        var left = ctx
        left.translateBy(x: 27, y: 46)
        left.rotate(by: .degrees(20 + flap))
        left.translateBy(x: -27, y: -46)
        left.fill(ellipse(23, 60, 7, 18), with: .color(flatBody))
        var right = ctx
        right.translateBy(x: 73, y: 46)
        right.rotate(by: .degrees(-20 - flap))
        right.translateBy(x: -73, y: -46)
        right.fill(ellipse(77, 60, 7, 18), with: .color(flatBody))

        // Body, belly, face
        ctx.fill(ellipse(50, 56, 30, 38), with: .color(flatBody))
        ctx.fill(ellipse(50, 64, 20, 28), with: .color(flatCream))
        ctx.fill(ellipse(50, 41, 21, 15), with: .color(flatCream))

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
        ctx.fill(ellipse(36, 47, 3.2, 3.2), with: .color(flatBlush))
        ctx.fill(ellipse(64, 47, 3.2, 3.2), with: .color(flatBlush))
        var beak = Path()
        beak.move(to: CGPoint(x: 44.5, y: 45))
        beak.addLine(to: CGPoint(x: 55.5, y: 45))
        beak.addLine(to: CGPoint(x: 50, y: 52))
        beak.closeSubpath()
        ctx.fill(beak, with: .color(flatOrange))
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
