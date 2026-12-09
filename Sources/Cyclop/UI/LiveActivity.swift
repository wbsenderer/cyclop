import SwiftUI

/// What the folded notch shows while music plays: it widens a little to each
/// side, with the cover on the left and the equalizer on the right — the way
/// the Dynamic Island does on a phone.
///
/// Drawing only. The interactive area of the folded panel stays exactly the
/// notch (see `NotchScreenPanel.applyActiveRect`), so the wings never swallow
/// a click on a menu bar item that happens to sit next to the cutout — the
/// click goes straight through to it.
struct LiveActivityView: View {
    @ObservedObject var media: MediaController
    @ObservedObject private var config = ConfigStore.shared
    let isOpen: Bool
    /// The folded notch this grows out of.
    let notchSize: CGSize

    /// What is on screen. Lags `wantsShow` on the way out, so the gap between
    /// two tracks — playback stops for a moment — does not fold the wings and
    /// open them again.
    @State private var shown = false
    /// Bright colour of the current cover, for the equalizer.
    @State private var accent: Color = .white

    private var wantsShow: Bool {
        config.liveActivity && !isOpen && media.track != nil && media.isPlaying
    }

    /// Each wing is a square as tall as the notch, plus a little air.
    private var wing: CGFloat { notchSize.height + 6 }

    private var radius: CGFloat { Theme.collapsedTopRadius }

    var body: some View {
        let width = notchSize.width + (shown ? 2 * wing : 0)
        ZStack {
            NotchShape(topRadius: radius, bottomRadius: Theme.collapsedBottomRadius + 3)
                .fill(Color.black)

            HStack(spacing: 0) {
                artwork
                    .frame(width: wing, height: notchSize.height)
                Spacer(minLength: 0)
                LiveEqualizer(isPlaying: media.isPlaying && shown, color: accent)
                    .frame(width: wing, height: notchSize.height)
            }
            .padding(.horizontal, radius)
            .opacity(shown ? 1 : 0)
        }
        .frame(width: width + 2 * radius, height: notchSize.height)
        .opacity(shown ? 1 : 0)
        .allowsHitTesting(false)
        .onAppear { updateAccent(media.artwork) }
        .onChange(of: media.artwork) { _, image in updateAccent(image) }
        .task(id: wantsShow) {
            if wantsShow {
                // A beat first: right after the panel closes, its own fold
                // would swallow the growth, and the wings would seem to have
                // simply been there.
                try? await Task.sleep(for: .milliseconds(350))
                if Task.isCancelled { return }
                withAnimation(Self.animation) { shown = true }
                return
            }
            // Opening the panel or switching the feature off takes the wings
            // away at once; music stopping waits a moment first.
            if !(isOpen || !config.liveActivity) {
                try? await Task.sleep(for: .seconds(3))
                if Task.isCancelled { return }
            }
            withAnimation(Self.animation) { shown = false }
        }
    }

    private static let animation = Animation.spring(response: 0.42, dampingFraction: 0.72)

    private func updateAccent(_ image: NSImage?) {
        guard let image, let color = ArtworkPalette.accent(from: image) else { return }
        withAnimation(.easeInOut(duration: 0.5)) { accent = color }
    }

    @ViewBuilder
    private var artwork: some View {
        let side = max(12, notchSize.height - 12)
        Group {
            if let image = media.artwork {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Theme.surfaceHover
                    Image(systemName: "music.note")
                        .font(.system(size: side * 0.5, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

/// Bars for the folded notch, moved by a clock rather than by a repeating
/// animation.
///
/// A `repeatForever` animation starts only when its value changes while the
/// view is on screen, and the folded notch is built long before anything
/// plays — so the bars stood still. A timeline just draws the next frame, and
/// pauses itself, costing nothing, whenever the music stops.
struct LiveEqualizer: View {
    let isPlaying: Bool
    let color: Color

    private static let speeds: [Double] = [5.3, 7.1, 6.2, 8.3]
    private static let phases: [Double] = [0, 1.4, 2.3, 0.8]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<4, id: \.self) { index in
                    Capsule()
                        .fill(color)
                        .frame(width: 2.5, height: height(index, at: t))
                }
            }
            .frame(height: 14)
        }
    }

    /// Two sines per bar at unrelated speeds, so the pattern never visibly
    /// repeats. Flat at the bottom while paused.
    private func height(_ index: Int, at t: Double) -> CGFloat {
        guard isPlaying else { return 3 }
        let speed = Self.speeds[index]
        let phase = Self.phases[index]
        let wave = (sin(t * speed + phase) + sin(t * speed * 0.57 + phase * 2)) / 2
        return 3 + CGFloat((wave + 1) / 2) * 11
    }
}
