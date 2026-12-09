import SwiftUI

/// Countdown and stopwatch. The big number on the left, everything that
/// changes it on the right.
struct TimerPane: View {
    @ObservedObject var timers: TimerStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            modePicker
            Group {
                switch timers.mode {
                case .countdown: countdown
                case .stopwatch: stopwatch
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // The finish has been seen once the pane is left.
        .onDisappear { timers.acknowledge() }
    }

    // MARK: - Mode

    private var modePicker: some View {
        HStack(spacing: 4) {
            modeButton(.countdown, title: localized("Timer"), symbol: "timer")
            modeButton(.stopwatch, title: localized("Stopwatch"), symbol: "stopwatch")
        }
    }

    private func modeButton(_ mode: TimerStore.Mode, title: String, symbol: String) -> some View {
        let selected = timers.mode == mode
        return Button {
            timers.mode = mode
        } label: {
            Label(title, systemImage: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(selected ? Color.white : Theme.secondary)
                .padding(.horizontal, 10)
                .frame(height: 22)
                .background(Capsule().fill(selected ? Theme.surfaceHover : Theme.surface))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Countdown

    private var countdown: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                TimelineView(.animation(minimumInterval: 0.2, paused: !timers.isCountdownRunning)) { context in
                    let left = timers.remaining(at: context.date)
                    let total = max(timers.duration, left)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: TimerStore.clock(left, countdown: true))
                            .font(.system(size: 46, weight: .light).monospacedDigit())
                            .foregroundStyle(timers.finishedAt != nil ? Color.red.opacity(0.9) : .white)
                            .contentTransition(.numericText(countsDown: true))
                        progressBar(fraction: total > 0 ? left / total : 0)
                    }
                }
                if timers.finishedAt != nil {
                    Text(localized("Done"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.red.opacity(0.9))
                }
            }
            .frame(width: 190, alignment: .leading)

            VStack(alignment: .leading, spacing: 10) {
                presets
                HStack(spacing: 6) {
                    roundButton("minus", enabled: !timers.isCountdownRunning) { timers.adjust(minutes: -1) }
                    primaryButton(
                        symbol: timers.isCountdownRunning ? "pause.fill" : "play.fill"
                    ) {
                        if timers.isCountdownRunning {
                            timers.pauseCountdown()
                        } else {
                            timers.startCountdown()
                        }
                    }
                    roundButton("plus", enabled: !timers.isCountdownRunning) { timers.adjust(minutes: 1) }
                    Spacer(minLength: 0)
                    roundButton(
                        "arrow.counterclockwise",
                        enabled: timers.isCountdownRunning || timers.isCountdownPaused || timers.finishedAt != nil
                    ) { timers.resetCountdown() }
                }
            }
        }
    }

    private var presets: some View {
        let columns = Array(repeating: GridItem(.fixed(58), spacing: 4), count: 4)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 4) {
            ForEach(TimerStore.presets, id: \.self) { minutes in
                let selected = !timers.isCountdownPaused && Int(timers.duration) == minutes * 60
                Button {
                    timers.setPreset(minutes: minutes)
                } label: {
                    Text(localized("%d min", minutes))
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(selected ? Color.white : Theme.secondary)
                        .frame(width: 58, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(selected ? Theme.surfaceHover : Theme.surface)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(timers.isCountdownRunning)
                .opacity(timers.isCountdownRunning ? 0.45 : 1)
            }
        }
    }

    private func progressBar(fraction: Double) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surface)
                Capsule()
                    .fill(Color.white.opacity(0.75))
                    .frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 4)
    }

    // MARK: - Stopwatch

    private var stopwatch: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                TimelineView(.animation(minimumInterval: 0.05, paused: !timers.isStopwatchRunning)) { context in
                    Text(verbatim: TimerStore.clock(timers.elapsed(at: context.date), tenths: true))
                        .font(.system(size: 46, weight: .light).monospacedDigit())
                        .foregroundStyle(.white)
                }
                HStack(spacing: 6) {
                    primaryButton(symbol: timers.isStopwatchRunning ? "pause.fill" : "play.fill") {
                        if timers.isStopwatchRunning {
                            timers.pauseStopwatch()
                        } else {
                            timers.startStopwatch()
                        }
                    }
                    roundButton("flag.fill", enabled: timers.isStopwatchRunning) { timers.lap() }
                    roundButton("arrow.counterclockwise", enabled: timers.hasStopwatchTime) { timers.resetStopwatch() }
                }
            }
            .frame(width: 190, alignment: .leading)

            laps
        }
    }

    private var laps: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 2) {
                ForEach(Array(timers.laps.enumerated()), id: \.offset) { index, mark in
                    let number = timers.laps.count - index
                    let previous = index + 1 < timers.laps.count ? timers.laps[index + 1] : 0
                    HStack {
                        Text(localized("Lap %d", number))
                            .foregroundStyle(Theme.secondary)
                        Spacer()
                        Text(verbatim: "+" + TimerStore.clock(mark - previous, tenths: true))
                            .foregroundStyle(Theme.tertiary)
                        Text(verbatim: TimerStore.clock(mark, tenths: true))
                            .foregroundStyle(.white)
                            .frame(width: 64, alignment: .trailing)
                    }
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(index == 0 ? Theme.surface : Color.clear)
                    )
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Buttons

    private func primaryButton(symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.black)
                .frame(width: 44, height: 30)
                .background(Capsule().fill(Color.white.opacity(0.92)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func roundButton(_ symbol: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Theme.surfaceHover))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }
}
