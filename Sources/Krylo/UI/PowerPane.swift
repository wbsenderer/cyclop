import SwiftUI

/// The scheduled power cuts. On the left a ring that drains towards the next
/// switch — green while the power is on and counting down to the cut, red
/// while it is off and counting down to its return. On the right the day as
/// a timeline with hours on it, what has passed dimmed and the next cut
/// picked out, and tomorrow in a line under it.
struct PowerPane: View {
    @ObservedObject var power: PowerStore
    @ObservedObject private var config = ConfigStore.shared

    static let off = Color(red: 1, green: 0.36, blue: 0.34)
    static let on = Color(red: 0.36, green: 0.86, blue: 0.55)

    var body: some View {
        // Once a minute for the countdowns; the store itself moves `now` at
        // the moments the state flips.
        TimelineView(.everyMinute) { context in
            let time = max(context.date, power.now)
            HStack(alignment: .top, spacing: 20) {
                VStack(spacing: 0) {
                    StatusRing(power: power, time: time)
                    Spacer(minLength: 4)
                    Text(footerText)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Theme.tertiary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: 136)

                VStack(alignment: .leading, spacing: 0) {
                    today(at: time)
                    Spacer(minLength: 8)
                    tomorrow
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .topTrailing) { refreshButton }
    }

    // MARK: - Today

    @ViewBuilder
    private func today(at time: Date) -> some View {
        if let day = power.day(offset: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    caption(localized("Today"), date: day.date)
                    if let was = power.previous[day.date] {
                        changedBadge(was: was)
                    }
                    Spacer(minLength: 4)
                    if day.totalMinutes > 0 {
                        Text(localized("%@ without power", SystemPane.duration(day.totalMinutes)))
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.trailing, 26)

                DayTimeline(day: day, now: time, height: 13, labels: true)

                chips(day, at: time)

                // What it was before the last change, in plain sight — like
                // the bot's "previous schedule". A tooltip in a panel that
                // never activates the app was too easy never to see.
                if let was = power.previous[day.date] {
                    Text(localized("was: %@", Self.list(was)))
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .strikethrough(color: Theme.tertiary)
                        .foregroundStyle(Theme.tertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        } else {
            Text(power.failed ? localized("Can't reach the schedule site") : localized("Loading schedule…"))
                .font(.system(size: 11))
                .foregroundStyle(Theme.tertiary)
                .padding(.top, 4)
        }
    }

    /// The day's cuts: gone ones struck through, the current one filled, the
    /// next one outlined with how long it lasts. All of them, wrapping onto a
    /// second line when the day has many — dropping some to fit hid the very
    /// cuts still ahead.
    private func chips(_ day: PowerStore.Day, at time: Date) -> some View {
        let next = day.outages.first { $0.start > time }
        return FlowLayout(spacing: 5, lineSpacing: 5) {
            if day.outages.isEmpty {
                Text(localized("No outages scheduled"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Self.on)
            }
            ForEach(day.outages) { outage in
                chip(outage, isNext: outage == next, at: time)
            }
        }
    }

    @ViewBuilder
    private func chip(_ outage: PowerStore.Outage, isNext: Bool, at time: Date) -> some View {
        let span = PowerStore.span(outage)
        let font = Font.system(size: 10.5, weight: .medium).monospacedDigit()
        if outage.end <= time {
            Text(verbatim: span)
                .font(font)
                .strikethrough(color: Theme.tertiary)
                .foregroundStyle(Theme.tertiary)
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(Capsule().fill(Color.white.opacity(0.05)))
        } else if outage.start <= time {
            Text(verbatim: "\(span) · \(localized("now"))")
                .font(font)
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(Capsule().fill(Self.off.opacity(0.75)))
        } else if isNext {
            Text(verbatim: "\(span) · \(SystemPane.duration(outage.minutes))")
                .font(font)
                .foregroundStyle(Self.off)
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(Capsule().fill(Self.off.opacity(0.12)))
                .overlay(Capsule().strokeBorder(Self.off.opacity(0.8), lineWidth: 1))
        } else {
            Text(verbatim: span)
                .font(font)
                .foregroundStyle(Color.white.opacity(0.8))
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(Capsule().fill(Color.white.opacity(0.08)))
        }
    }

    // MARK: - Tomorrow

    /// One line when there is nothing yet; when there is, the hours in words
    /// and a thin bar under them, so the shape of tomorrow is seen at once.
    @ViewBuilder
    private var tomorrow: some View {
        if let day = power.day(offset: 1) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    caption(localized("Tomorrow"), date: day.date)
                    if let was = power.previous[day.date] {
                        changedBadge(was: was)
                    }
                    Spacer(minLength: 6)
                    Text(day.outages.isEmpty
                         ? localized("No outages scheduled")
                         : day.outages.map { PowerStore.span($0) }.joined(separator: " · "))
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(day.outages.isEmpty ? Self.on : Color.white.opacity(0.85))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                DayTimeline(day: day, now: nil, height: 6, labels: false)
            }
            .padding(.top, 8)
            .overlay(alignment: .top) { divider }
        } else {
            HStack(spacing: 6) {
                Image(systemName: "calendar")
                    .font(.system(size: 10.5))
                Text(localized("No schedule for tomorrow yet"))
                    .font(.system(size: 10.5))
            }
            .foregroundStyle(Theme.tertiary)
            .padding(.top, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { divider }
        }
    }

    private var divider: some View {
        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5)
    }

    // MARK: - Bits

    private func caption(_ title: String, date: Date) -> some View {
        Text(verbatim: "\(title) · \(Self.weekday(date))".uppercased())
            .font(.system(size: 9, weight: .semibold))
            .tracking(0.5)
            .foregroundStyle(Theme.tertiary)
            .lineLimit(1)
    }

    private func changedBadge(was: [PowerStore.Outage]) -> some View {
        Label(localized("Schedule changed"), systemImage: "exclamationmark.arrow.circlepath")
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(Color.orange)
            .lineLimit(1)
            .help(localized("was: %@", Self.list(was)))
    }

    private static func list(_ outages: [PowerStore.Outage]) -> String {
        outages.isEmpty
            ? localized("No outages scheduled")
            : outages.map { PowerStore.span($0) }.joined(separator: ", ")
    }

    private var footerText: String {
        let approved = power.day(offset: 0)?.approvedSince
            .flatMap { $0.split(separator: " ").last.map { String($0) } }
        if let approved {
            return localized("Queue %@ · updated %@", config.powerQueue, approved)
        }
        return localized("Queue %@", config.powerQueue)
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

    /// "чт 10", "Thu 10".
    private static func weekday(_ date: Date) -> String {
        weekdayFormatter.string(from: date)
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: ",", with: "")
    }

    private static let weekdayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: appLanguage)
        formatter.timeZone = PowerStore.timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEEd")
        return formatter
    }()
}

// MARK: - Ring

/// The countdown to the next switch, drawn as what is left of the current
/// stretch: full when the power has just come back (or just gone), empty at
/// the moment it flips. A soft glow of the same colour sits behind it, so the
/// state reads at a glance.
private struct StatusRing: View {
    @ObservedObject var power: PowerStore
    let time: Date

    private struct Look {
        var color: Color
        var left: Double
        var center: String?
        var symbol: String?
        var caption: String
        var title: String
        var subtitle: String
    }

    private var look: Look {
        switch power.phase(at: time) {
        case .unknown:
            return Look(
                color: Color.white.opacity(0.4), left: 1, center: nil, symbol: "bolt.horizontal",
                caption: "",
                title: power.failed ? localized("No Schedule") : localized("Loading schedule…"),
                subtitle: power.failed ? localized("Can't reach the schedule site") : ""
            )
        case .on(let next?):
            return Look(
                color: PowerPane.on,
                left: Self.left(from: power.lastReturn(before: time), to: next.start, at: time),
                center: Self.clock(until: next.start, from: time), symbol: nil,
                caption: localized("until it goes"),
                title: localized("Power On"),
                subtitle: localized("off at %@", PowerStore.clock.string(from: next.start))
            )
        case .on(nil):
            return Look(
                color: PowerPane.on, left: 1, center: nil, symbol: "checkmark",
                caption: "",
                title: localized("Power On"),
                subtitle: localized("No more outages scheduled")
            )
        case .off(let outage):
            return Look(
                color: PowerPane.off,
                left: Self.left(from: outage.start, to: outage.end, at: time),
                center: Self.clock(until: outage.end, from: time), symbol: nil,
                caption: localized("until it's back"),
                title: localized("Power Off"),
                subtitle: localized("on at %@", PowerStore.clock.string(from: outage.end))
            )
        }
    }

    var body: some View {
        let current = look
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(RadialGradient(
                        colors: [current.color.opacity(0.22), current.color.opacity(0)],
                        center: .center, startRadius: 10, endRadius: 64
                    ))
                    .frame(width: 128, height: 128)
                Circle()
                    .stroke(current.color.opacity(0.16), lineWidth: 8)
                    .frame(width: 90, height: 90)
                Circle()
                    .trim(from: 0, to: current.left)
                    .stroke(current.color, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 90, height: 90)
                    .animation(.easeInOut(duration: 0.6), value: current.left)
                VStack(spacing: 1) {
                    if let center = current.center {
                        Text(verbatim: center)
                            .font(.system(size: 23, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                    } else if let symbol = current.symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(current.color)
                    }
                    if !current.caption.isEmpty {
                        Text(current.caption)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .frame(width: 74)
            }
            .frame(width: 128, height: 98)

            HStack(spacing: 6) {
                Circle()
                    .fill(current.color)
                    .frame(width: 7, height: 7)
                Text(current.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if !current.subtitle.isEmpty {
                Text(current.subtitle)
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: current.title)
    }

    /// Share of the stretch still ahead, 0...1.
    private static func left(from start: Date, to end: Date, at time: Date) -> Double {
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return 0 }
        return min(1, max(0, end.timeIntervalSince(time) / total))
    }

    /// "1:14", "0:09" — whole minutes, rounded up so it never reads 0:00
    /// before the switch.
    private static func clock(until end: Date, from time: Date) -> String {
        let minutes = max(0, Int((end.timeIntervalSince(time) / 60).rounded(.up)))
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }
}

// MARK: - Timeline

/// A day as a bar with hours under it: green where the power is on, red where
/// it is scheduled off. With `now`, what has passed is dimmed — the cuts
/// already over fade — and a white tick marks the moment.
private struct DayTimeline: View {
    let day: PowerStore.Day
    let now: Date?
    let height: CGFloat
    let labels: Bool

    private static let length: TimeInterval = 24 * 3600

    private func fraction(_ date: Date) -> CGFloat {
        CGFloat(min(max(date.timeIntervalSince(day.date) / Self.length, 0), 1))
    }

    var body: some View {
        VStack(spacing: 3) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let nowFraction = now.map { fraction($0) }
                ZStack(alignment: .leading) {
                    Rectangle().fill(PowerPane.on.opacity(0.3))
                    ForEach(day.outages) { outage in
                        let over = now.map { outage.end <= $0 } ?? false
                        Rectangle()
                            .fill(PowerPane.off.opacity(over ? 0.4 : 0.95))
                            .frame(width: max(2, width * (fraction(outage.end) - fraction(outage.start))))
                            .offset(x: width * fraction(outage.start))
                    }
                    if let nowFraction {
                        Rectangle()
                            .fill(Color.black.opacity(0.38))
                            .frame(width: width * nowFraction)
                    }
                }
                .clipShape(Capsule())
                .overlay(alignment: .leading) {
                    if let nowFraction, nowFraction > 0, nowFraction < 1 {
                        Capsule()
                            .fill(Color.white)
                            .frame(width: 2.5, height: height + 8)
                            .shadow(color: .black.opacity(0.6), radius: 1.5)
                            .offset(x: width * nowFraction - 1.25)
                    }
                }
            }
            .frame(height: height)
            .padding(.top, labels && now != nil ? 4 : 0)

            if labels {
                HStack(spacing: 0) {
                    ForEach(["00", "06", "12", "18", "24"], id: \.self) { hour in
                        Text(verbatim: hour)
                            .font(.system(size: 9, weight: .medium).monospacedDigit())
                            .foregroundStyle(Theme.tertiary)
                        if hour != "24" { Spacer(minLength: 0) }
                    }
                }
            }
        }
    }
}

// MARK: - Flow

/// Left to right, wrapping to the next line when the row is full.
private struct FlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var line: CGFloat = 0
        var widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += line + lineSpacing
                line = 0
            }
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, width), height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var line: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += line + lineSpacing
                line = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            line = max(line, size.height)
        }
    }
}
