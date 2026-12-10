import SwiftUI

/// What sits in the left wing of the folded notch while music plays.
enum NotchCompanion: String, CaseIterable, Identifiable {
    /// The album cover, as before.
    case cover
    /// A small penguin of our own, dancing to the glow's tempo.
    case penguin

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cover: localized("Cover")
        case .penguin: localized("Penguin")
        }
    }

    /// The setting as saved. The 3D penguin and the GIF are gone; whoever had
    /// picked them gets the penguin that is left rather than nothing.
    @MainActor
    static var current: NotchCompanion {
        let raw = ConfigStore.shared.notchCompanion
        if let known = NotchCompanion(rawValue: raw) { return known }
        return raw == "cover" || raw.isEmpty ? .cover : .penguin
    }
}

// MARK: - Penguin

/// An original penguin, drawn rather than loaded: it stays sharp at any size
/// and dances to whatever tempo the glow is set to.
///
/// Authored on a 100 × 100 canvas. On each beat it leans to the other side,
/// bobs up between beats, flaps, lifts the foot it is leaning away from, and
/// blinks now and then. Standing still it does not move at all: the timeline
/// is paused, so a penguin kept out all day next to the clock costs nothing.
struct DancingPenguin: View {
    let isPlaying: Bool
    /// Beats per minute — the glow's speed, so the two keep time together.
    var bpm: Double = 120

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isPlaying)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                Self.drawFlat(in: &ctx, size: size, time: time, bpm: bpm, dancing: isPlaying)
            }
        }
        .allowsHitTesting(false)
    }

    private static func ellipse(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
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
