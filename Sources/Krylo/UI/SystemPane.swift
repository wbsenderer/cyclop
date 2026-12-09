import SwiftUI

/// Four numbers on the left, the culprits on the right: the pane is opened
/// when something feels slow, and the first question is what, the second who.
struct SystemPane: View {
    @ObservedObject var monitor: SystemMonitor

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 4) {
                cpuRow
                memoryRow
                networkRow
                if let battery = monitor.battery {
                    batteryRow(battery)
                }
            }
            .frame(width: 270)

            processes
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { monitor.start() }
        .onDisappear { monitor.stop() }
    }

    // MARK: - Rows

    private var cpuRow: some View {
        row(symbol: "cpu", title: localized("Processor")) {
            Sparkline(values: monitor.cpuHistory)
                .frame(width: 70, height: 16)
            Text(verbatim: Self.percent(monitor.cpu))
                .frame(width: 40, alignment: .trailing)
        }
    }

    private var memoryRow: some View {
        let fraction = monitor.memoryTotal > 0 ? Double(monitor.memoryUsed) / Double(monitor.memoryTotal) : 0
        return row(symbol: "memorychip", title: localized("Memory")) {
            meter(fraction)
            Text(localized("%@ of %@", Self.gigabytes(monitor.memoryUsed), Self.gigabytes(monitor.memoryTotal)))
                .frame(width: 92, alignment: .trailing)
        }
    }

    private var networkRow: some View {
        row(symbol: "network", title: localized("Network")) {
            Text(verbatim: "↓ " + Self.speed(monitor.download))
                .frame(width: 72, alignment: .trailing)
            Text(verbatim: "↑ " + Self.speed(monitor.upload))
                .foregroundStyle(Theme.secondary)
                .frame(width: 72, alignment: .trailing)
        }
    }

    private func batteryRow(_ battery: SystemMonitor.Battery) -> some View {
        row(symbol: Self.batterySymbol(battery), title: localized("Battery")) {
            Text(verbatim: Self.batteryNote(battery))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
            Text(verbatim: "\(battery.percent) %")
                .frame(width: 40, alignment: .trailing)
        }
    }

    private func row<Value: View>(
        symbol: String,
        title: String,
        @ViewBuilder value: () -> Value
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 16)
            Text(title)
                .foregroundStyle(.white)
            Spacer(minLength: 6)
            value()
        }
        .font(.system(size: 11, weight: .medium).monospacedDigit())
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.surface)
        )
    }

    private func meter(_ fraction: Double) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Theme.surfaceHover)
            Capsule()
                .fill(fraction > 0.85 ? Color.orange : Color.white.opacity(0.75))
                .frame(width: 50 * min(max(fraction, 0), 1))
        }
        .frame(width: 50, height: 4)
    }

    // MARK: - Processes

    private var processes: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(localized("Heaviest right now").uppercased())
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(Theme.tertiary)
                .padding(.leading, 4)
                .padding(.bottom, 2)
            ForEach(monitor.topProcesses) { process in
                HStack(spacing: 6) {
                    Text(verbatim: process.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.white)
                    Spacer(minLength: 4)
                    Text(verbatim: String(format: "%.0f %%", process.cpu))
                        .foregroundStyle(process.cpu >= 80 ? Color.orange : Theme.secondary)
                }
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .padding(.horizontal, 6)
                .frame(height: 22)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    // MARK: - Formatting

    static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded())) %"
    }

    static func gigabytes(_ bytes: UInt64) -> String {
        String(format: "%.1f", Double(bytes) / 1_073_741_824) + " " + localized("GB")
    }

    static func speed(_ bytesPerSecond: Double) -> String {
        let kb = bytesPerSecond / 1024
        if kb < 1 { return "0 " + localized("KB/s") }
        if kb < 1024 { return String(format: "%.0f ", kb) + localized("KB/s") }
        return String(format: "%.1f ", kb / 1024) + localized("MB/s")
    }

    static func batterySymbol(_ battery: SystemMonitor.Battery) -> String {
        if battery.isCharging { return "battery.100percent.bolt" }
        switch battery.percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    static func batteryNote(_ battery: SystemMonitor.Battery) -> String {
        if battery.isCharging {
            if let minutes = battery.minutesToFull {
                return localized("full in %@", duration(minutes))
            }
            return localized("Charging")
        }
        if battery.onPower { return localized("On power") }
        if let minutes = battery.minutesToEmpty {
            return localized("%@ left", duration(minutes))
        }
        return localized("Estimating…")
    }

    static func duration(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return localized("%d min", m) }
        return localized("%d h %d min", h, m)
    }
}

/// The last minute of processor load, as a line.
private struct Sparkline: View {
    let values: [Double]

    var body: some View {
        GeometryReader { proxy in
            let points = values.suffix(60)
            let step = proxy.size.width / CGFloat(max(points.count - 1, 1))
            Path { path in
                for (index, value) in points.enumerated() {
                    let point = CGPoint(
                        x: CGFloat(index) * step,
                        y: proxy.size.height * (1 - CGFloat(min(max(value, 0), 1)))
                    )
                    if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
            }
            .stroke(Color.white.opacity(0.7), style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
        }
    }
}
