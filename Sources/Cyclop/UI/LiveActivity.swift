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
                EqualizerBars(isAnimating: media.isPlaying, color: Color.white.opacity(0.85))
                    .frame(width: wing, height: notchSize.height)
            }
            .padding(.horizontal, radius)
            .opacity(shown ? 1 : 0)
        }
        .frame(width: width + 2 * radius, height: notchSize.height)
        .opacity(shown ? 1 : 0)
        .allowsHitTesting(false)
        .task(id: wantsShow) {
            if wantsShow {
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

    private static let animation = Animation.spring(response: 0.38, dampingFraction: 0.82)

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
