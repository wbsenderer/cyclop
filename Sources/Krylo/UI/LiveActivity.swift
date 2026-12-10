import SwiftUI

/// What the folded notch shows while something is going on: it widens a
/// little to each side — the way the Dynamic Island does on a phone — with the
/// cover and an equalizer while music plays, or the time while a timer or the
/// stopwatch runs.
///
/// Drawing only. The interactive area of the folded panel stays exactly the
/// notch (see `NotchScreenPanel.applyActiveRect`), so the wings never swallow
/// a click on a menu bar item that happens to sit next to the cutout — the
/// click goes straight through to it.
struct LiveActivityView: View {
    @ObservedObject var media: MediaController
    @ObservedObject var timers: TimerStore
    @ObservedObject var power: PowerStore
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
    /// A fresh hue per track, for the "random" glow.
    @State private var randomHue = Double.random(in: 0..<1)

    private var glowStyle: NotchGlow.Style {
        NotchGlow.Style(rawValue: config.notchGlow) ?? .cover
    }

    /// Only around music: a timer is information, the glow is mood.
    private var glows: Bool { shown && content == .music && glowStyle != .off }

    /// What the wings are about, most urgent first: a countdown that has just
    /// rung outranks one still running, which outranks the stopwatch, which
    /// outranks the music, which outranks the companion kept on for company.
    /// A power cut about to start sits right under the rung timer — there are
    /// minutes left to save work or put the kettle on, and nothing else in
    /// the notch is that pressing. A cut already under way is old news: it
    /// shows only when asked to, and only when nothing livelier is on.
    private enum Content: Equatable {
        case finished, powerWarning, countdown, stopwatch, music, powerOff, idle
    }

    private var content: Content? {
        if timers.finishedAt != nil { return .finished }
        if powerWarning != nil { return .powerWarning }
        if timers.isCountdownRunning { return .countdown }
        if timers.isStopwatchRunning { return .stopwatch }
        if media.track != nil && media.isPlaying { return .music }
        if powerOutage != nil { return .powerOff }
        if config.showClock { return .idle }
        return nil
    }

    /// The cut starting within the warning time. `power.now` moves at the
    /// moment the warning should begin and again when the cut starts.
    private var powerWarning: PowerStore.Outage? {
        guard config.powerWarnInNotch else { return nil }
        return power.upcoming(within: config.powerWarnMinutes, at: max(Date(), power.now))
    }

    /// The cut under way, when the user wants it kept in sight.
    private var powerOutage: PowerStore.Outage? {
        guard config.powerShowWhileOff,
              case .off(let outage) = power.phase(at: max(Date(), power.now)) else { return nil }
        return outage
    }

    /// The penguin dances with the music, and on its own next to the clock —
    /// standing still it looked broken. About 30 frames a second of a tiny
    /// canvas: a fraction of a percent of CPU.
    private var dancing: Bool {
        shown && (content == .idle || (content == .music && media.isPlaying))
    }

    private var wantsShow: Bool {
        config.liveActivity && !isOpen && content != nil
    }

    /// Each wing is a square as tall as the notch, plus a little air — or
    /// wide enough for the time, which is wider than a cover. Both wings are
    /// the same width whatever they hold: the notch has to stay centred.
    private var wing: CGFloat {
        let square = notchSize.height + 6
        switch content {
        case .countdown, .finished:
            return max(square, timers.remaining() >= 3600 ? 66 : 52)
        case .stopwatch:
            return max(square, timers.elapsed() >= 3600 ? 66 : 52)
        case .idle:
            // Room for a clock time on the right.
            return max(square, 50)
        case .powerWarning, .powerOff:
            // A time with a word in front: "в 22:00", "до 00:00".
            return max(square, 66)
        case .music, nil:
            return square
        }
    }

    private var radius: CGFloat { Theme.collapsedTopRadius }

    var body: some View {
        let width = notchSize.width + (shown ? 2 * wing : 0)
        ZStack {
            // Under the black plate, so only what spills past its edge shows.
            if glows {
                NotchGlow(
                    style: glowStyle,
                    accent: accent,
                    randomColor: Color(hue: randomHue, saturation: 0.85, brightness: 1),
                    topRadius: radius,
                    bottomRadius: Theme.collapsedBottomRadius + 3,
                    isPlaying: media.isPlaying,
                    bpm: config.glowSpeed,
                    intensity: config.glowIntensity
                )
                .transition(.opacity)
            }
            NotchShape(topRadius: radius, bottomRadius: Theme.collapsedBottomRadius + 3)
                .fill(Color.black)

            HStack(spacing: 0) {
                leftWing
                    .frame(width: wing, height: notchSize.height)
                Spacer(minLength: 0)
                rightWing
                    .frame(width: wing, height: notchSize.height)
            }
            .padding(.horizontal, radius)
            .opacity(shown ? 1 : 0)
        }
        .frame(width: width + 2 * radius, height: notchSize.height)
        .opacity(shown ? 1 : 0)
        .allowsHitTesting(false)
        .animation(Self.animation, value: content)
        .animation(Self.animation, value: wing)
        .onAppear { updateAccent(media.artwork) }
        .onChange(of: media.artwork) { _, image in updateAccent(image) }
        .onChange(of: media.track?.key) { _, _ in
            withAnimation(.easeInOut(duration: 0.8)) { randomHue = Double.random(in: 0..<1) }
        }
        .animation(.easeInOut(duration: 0.5), value: glows)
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

    @ViewBuilder
    private var leftWing: some View {
        switch content {
        case .finished:
            FinishedBell()
        case .countdown:
            Image(systemName: "timer")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.orange)
        case .stopwatch:
            Image(systemName: "stopwatch")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.green)
        case .powerWarning:
            PowerWarningBolt()
        case .powerOff:
            Image(systemName: "bolt.slash.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(red: 1, green: 0.36, blue: 0.34))
        case .idle:
            // The date beside the time — unless the penguin keeps watch there.
            if NotchCompanion.current == .penguin {
                companion
            } else {
                TimelineView(.everyMinute) { context in
                    Text(verbatim: Self.day(context.date))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        case .music, nil:
            companion
        }
    }

    /// "Чт 10", "Thu 10" — in the language the app runs in.
    private static func day(_ date: Date) -> String {
        dayFormatter.string(from: date)
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: ",", with: "")
            .sentenceCased
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: appLanguage)
        formatter.setLocalizedDateFormatFromTemplate("EEEd")
        return formatter
    }()

    /// The cover or the penguin.
    @ViewBuilder
    private var companion: some View {
        let side = max(12, notchSize.height - 10)
        switch NotchCompanion.current {
        case .penguin:
            DancingPenguin(isPlaying: dancing, bpm: config.glowSpeed)
                .frame(width: side + 2, height: side + 2)
        case .cover:
            artwork
        }
    }

    @ViewBuilder
    private var rightWing: some View {
        switch content {
        case .finished:
            Text(verbatim: "0:00")
                .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color.red)
        case .countdown:
            // Once a second is all a folded clock needs.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(verbatim: TimerStore.clock(timers.remaining(at: context.date), countdown: true))
                    .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.orange)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        case .stopwatch:
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(verbatim: TimerStore.clock(timers.elapsed(at: context.date)))
                    .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.green)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        case .idle:
            // A clock, so the wing on the right is not just black. Ticks once
            // a minute, on the minute.
            TimelineView(.everyMinute) { context in
                Text(context.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                    .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        case .powerWarning:
            // When it goes: the time, not a countdown — "at 18:00" is what
            // people plan around. With the word, so it is not read as a clock.
            powerTime(powerWarning?.start, format: "at %@", color: .orange)
        case .powerOff:
            // When it comes back. A bare "00:00" read as a timer run out.
            powerTime(powerOutage?.end, format: "till %@", color: Color(red: 0.36, green: 0.86, blue: 0.55))
        case .music, nil:
            LiveEqualizer(isPlaying: media.isPlaying && shown, color: accent)
        }
    }

    @ViewBuilder
    private func powerTime(_ date: Date?, format: String, color: Color) -> some View {
        if let date {
            Text(verbatim: localized(format, PowerStore.clock.string(from: date)))
                .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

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

/// A bell that keeps nodding until the countdown is acknowledged.
private struct FinishedBell: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Image(systemName: "bell.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.red)
                .rotationEffect(.degrees(sin(t * 14) * 14), anchor: .top)
        }
    }
}

/// Light spilling from the widened notch while music plays, pulsing like the
/// ring on a speaker.
///
/// The pulse is a rhythm, not the music's: a kick at about 120 beats a minute
/// over two slow waves. Following the real sound would mean capturing system
/// audio for as long as anything plays — a permission and a cost out of
/// proportion to a decoration.
struct NotchGlow: View {
    enum Style: String, CaseIterable, Identifiable {
        case off, cover, rainbow, random
        var id: String { rawValue }

        var title: String {
            switch self {
            case .off: localized("Off")
            case .cover: localized("Cover")
            case .rainbow: localized("Rainbow")
            case .random: localized("Random")
            }
        }
    }

    let style: Style
    let accent: Color
    let randomColor: Color
    let topRadius: CGFloat
    let bottomRadius: CGFloat
    let isPlaying: Bool
    /// Beats per minute of the pulse.
    var bpm: Double = 120
    /// 1 is the original strength; below dims and narrows, above widens and
    /// brightens.
    var intensity: Double = 1

    private static let rainbow: [Color] = [
        .red, .orange, .yellow, .green, .mint, .cyan, .blue, .purple, .pink, .red,
    ]

    var body: some View {
        // Paused with the music: a still glow costs no frames at all.
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let beat = isPlaying ? Self.beat(at: t, bpm: bpm) : 0.35
            let shape = NotchShape(topRadius: topRadius, bottomRadius: bottomRadius)
            // Strength widens the halo in proportion and brightens it until
            // it is fully opaque; past that, more width is all there is.
            let k = intensity
            ZStack {
                shape
                    .stroke(paint(at: t), lineWidth: 5 * k)
                    .blur(radius: (9 + 9 * beat) * k)
                    .opacity(min(1, (0.45 + 0.55 * beat) * min(k, 1.3)))
                shape
                    .stroke(paint(at: t), lineWidth: 1.6 * max(0.6, min(k, 1.5)))
                    .blur(radius: 1.5)
                    .opacity(min(1, (0.55 + 0.45 * beat) * min(k, 1.2)))
            }
        }
        .allowsHitTesting(false)
    }

    private func paint(at t: Double) -> AnyShapeStyle {
        switch style {
        case .rainbow:
            AnyShapeStyle(AngularGradient(colors: Self.rainbow, center: .center, angle: .degrees(t * 80)))
        case .random:
            AnyShapeStyle(randomColor)
        case .cover, .off:
            AnyShapeStyle(accent)
        }
    }

    /// 0…1: a sharp attack decaying within the beat, on top of two slow
    /// waves so no two bars look alike.
    private static func beat(at t: Double, bpm: Double) -> Double {
        let phase = (t * bpm / 60).truncatingRemainder(dividingBy: 1)
        let kick = exp(-phase * 5)
        let swell = (sin(t * 1.7) + sin(t * 2.9 + 1.3)) / 4 + 0.5
        return min(1, 0.6 * kick + 0.4 * swell)
    }
}

/// The warning before a scheduled cut: an orange bolt that breathes, so it
/// is noticed from the corner of an eye without flashing.
private struct PowerWarningBolt: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20)) { context in
            let phase = context.date.timeIntervalSinceReferenceDate
            let pulse = 0.55 + 0.45 * (0.5 + 0.5 * sin(phase * 2 * .pi / 1.6))
            Image(systemName: "bolt.trianglebadge.exclamationmark.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.orange)
                .opacity(pulse)
        }
    }
}
