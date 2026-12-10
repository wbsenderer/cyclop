import SwiftUI

/// Rows of the power schedule section. Split out of `SettingsPane.swift`;
/// the state they read lives there.
extension SettingsPane {
    /// Light around the widened notch while music plays.
    var powerQueueRow: some View {
        let queues = PowerStore.queues
        let index = queues.firstIndex(of: config.powerQueue) ?? 0
        return HStack(spacing: 8) {
            Image(systemName: "bolt.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 16)
            Text(localized("Queue"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            stepButton("minus", enabled: index > 0) { config.powerQueue = queues[index - 1] }
            Text(config.powerQueue)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 30)
            stepButton("plus", enabled: index < queues.count - 1) { config.powerQueue = queues[index + 1] }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
    }

    var powerWarnRow: some View {
        let available = (config.liveActivity && config.powerWarnInNotch) || config.powerNotify
        return HStack(spacing: 8) {
            Image(systemName: "timer")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 16)
            Text(localized("Warn Before"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            HStack(spacing: 3) {
                ForEach(ConfigStore.powerWarnChoices, id: \.self) { minutes in
                    let selected = minutes == config.powerWarnMinutes
                    Button {
                        config.powerWarnMinutes = minutes
                    } label: {
                        Text(localized("%d min", minutes))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(selected ? Color.white : Theme.secondary)
                            .padding(.horizontal, 8)
                            .frame(height: 20)
                            .background(Capsule().fill(selected ? Theme.surfaceHover : Color.clear))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .disabled(!available)
        .opacity(available ? 1 : 0.4)
    }
}
