import SwiftUI

/// The scheduled power cuts: what is happening now on the left, the shape of
/// today and tomorrow on the right.
struct PowerPane: View {
    @ObservedObject var power: PowerStore
    @ObservedObject private var config = ConfigStore.shared

    private static let off = Color(red: 1, green: 0.36, blue: 0.34)
    private static let on = Color(red: 0.36, green: 0.86, blue: 0.55)

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            status
                .frame(width: 200, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 12) {
                dayRow(offset: 0, title: localized("Today"))
                dayRow(offset: 1, title: localized("Tomorrow"))
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .topTrailing) { refreshButton }
        // A change has been seen once the pane is left.
        .onDisappear { power.acknowledgeChanges() }
    }

    // MARK: - Now

    private var status: some View {
        // Ticks once a minute for the countdown; the store itself moves `now`
        // at the moments the state flips.
        TimelineView(.everyMinute) { context in
            let time = max(context.date, power.now)
            VStack(alignment: .leading, spacing: 6) {
                switch power.phase(at: time) {
                case .unknown:
                    headline(power.failed ? localized("No Schedule") : localized("Loading schedule…"),
                             color: Theme.secondary)
                    if power.failed {
                        note(localized("Can't reach the schedule site"))
                    }
                case .on(let next):
                    headline(localized("Power On"), color: Self.on)
                    if let next {
                        note(localized("Off at %@ · in %@",
                                       PowerStore.clock.string(from: next.start),
                                       SystemPane.duration(Self.minutes(until: next.start, from: time))))
                    } else {
                        note(localized("No more outages scheduled"))
                    }
                case .off(let outage):
                    headline(localized("Power Off"), color: Self.off)
                    note(localized("On at %@ · in %@",
                                   PowerStore.clock.string(from: outage.end),
                                   SystemPane.duration(Self.minutes(until: outage.end, from: time))))
                }
                Spacer(minLength: 0)
                footer
            }
        }
    }

    private func headline(_ text: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(color)
                .frame(width: 10, height: 10)
                .shadow(color: color.opacity(0.7), radius: 5)
            Text(text)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
            .foregroundStyle(Theme.secondary)
            .lineLimit(2)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 3) {
            if !power.previous.isEmpty {
                Label(localized("Schedule changed"), systemImage: "exclamationmark.arrow.circlepath")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.orange)
            }
            Text(footerText)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(Theme.tertiary)
                .lineLimit(1)
        }
    }

    private var footerText: String {
        let approved = power.day(offset: 0)?.approvedSince
            .flatMap { $0.split(separator: " ").last.map { String($0) } }
        if let approved {
            return localized("Queue %@ · updated %@", config.powerQueue, approved)
        }
        return localized("Queue %@", config.powerQueue)
    }

    // MARK: - Days

    @ViewBuilder
    private func dayRow(offset: Int, title: String) -> some View {
        let day = power.day(offset: offset)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(title.uppercased())
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(0.5)
                    .foregroundStyle(Theme.tertiary)
                Spacer(minLength: 4)
                if let day, day.totalMinutes > 0 {
                    Text(localized("%@ without power", SystemPane.duration(day.totalMinutes)))
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(Theme.secondary)
                }
            }
            .padding(.trailing, offset == 0 ? 26 : 0)

            if let day {
                DayBar(day: day, now: offset == 0 ? max(Date(), power.now) : nil, offColor: Self.off, onColor: Self.on)
                    .frame(height: 12)
                Text(day.outages.isEmpty
                     ? localized("No outages scheduled")
                     : day.outages.map { PowerStore.span($0) }.joined(separator: "  ·  "))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(day.outages.isEmpty ? Self.on : Color.white.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let was = power.previous[day.date] {
                    Text(localized("was: %@", was.isEmpty
                                   ? localized("No outages scheduled")
                                   : was.map { PowerStore.span($0) }.joined(separator: ", ")))
                        .font(.system(size: 9.5))
                        .strikethrough()
                        .foregroundStyle(Theme.tertiary)
                        .lineLimit(1)
                }
            } else {
                Text(offset == 0 ? localized("Loading schedule…") : localized("No schedule for tomorrow yet"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.tertiary)
            }
        }
    }

    private var refreshButton: some View {
        Button {
            power.refreshNow()
        } label: {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.tertiary)
                .rotationEffect(.degrees(power.loading ? 360 : 0))
                .animation(power.loading ? .linear(duration: 0.8).repeatForever(autoreverses: false) : .default,
                           value: power.loading)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(localized("Refresh Schedule"))
    }

    private static func minutes(until date: Date, from time: Date) -> Int {
        max(0, Int((date.timeIntervalSince(time) / 60).rounded(.up)))
    }
}

/// A day as a bar: green where the power is on, red where it is scheduled
/// off, a white tick at the current time.
private struct DayBar: View {
    let day: PowerStore.Day
    let now: Date?
    let offColor: Color
    let onColor: Color

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let length: TimeInterval = 24 * 3600
            ZStack(alignment: .leading) {
                Capsule().fill(onColor.opacity(0.28))
                ForEach(day.outages) { outage in
                    let start = max(0, outage.start.timeIntervalSince(day.date)) / length
                    let end = min(length, outage.end.timeIntervalSince(day.date)) / length
                    Rectangle()
                        .fill(offColor.opacity(0.9))
                        .frame(width: max(2, width * (end - start)))
                        .offset(x: width * start)
                }
            }
            // The cuts are clipped to the bar's rounded ends; the tick for
            // now is drawn over it, and may stand a little taller.
            .clipShape(Capsule())
            .overlay(alignment: .leading) {
                if let now {
                    let position = now.timeIntervalSince(day.date) / length
                    if position >= 0 && position <= 1 {
                        Capsule()
                            .fill(Color.white)
                            .frame(width: 2.5, height: proxy.size.height + 6)
                            .offset(x: width * position - 1.25)
                            .shadow(color: .black.opacity(0.6), radius: 1.5)
                    }
                }
            }
        }
    }
}
