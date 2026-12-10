import Foundation
@preconcurrency import UserNotifications

/// One macOS notification before each scheduled cut, as long before as the
/// notch warning ("Warn Before" in Settings).
///
/// Handed to the system in advance rather than posted at the moment, so it
/// arrives on time even while the app is busy, asleep in a sleeping Mac's
/// timers, or quit. Every refresh replaces the whole set, so a changed
/// schedule never leaves a warning for a cut that is no longer there.
@MainActor
enum PowerNotifier {
    private static let prefix = "krylo.power."
    private static let delegate = PresentWhileActive()
    private static var lastKey: String?

    /// Replaces the pending warnings with ones for `outages`. Back-to-back
    /// cuts are one cut and get one warning.
    static func reschedule(_ outages: [PowerStore.Outage], queue: String) {
        // Running straight from SwiftPM there is no bundle, and the
        // notification center refuses to exist without one.
        guard Bundle.main.bundleIdentifier != nil else { return }
        let enabled = ConfigStore.shared.powerNotify
        let minutes = ConfigStore.shared.powerWarnMinutes
        let runs = merged(outages)

        // Settings changes arrive one per keystroke of any field; only a
        // change to what would be scheduled is worth a round trip.
        let key = "\(enabled)|\(minutes)|\(queue)|" + runs.map { "\($0.start.timeIntervalSince1970)-\($0.end.timeIntervalSince1970)" }.joined(separator: ",")
        guard key != lastKey else { return }
        lastKey = key

        let now = Date()
        let requests: [UNNotificationRequest] = enabled ? runs.compactMap { run in
            let fire = run.start.addingTimeInterval(-TimeInterval(minutes * 60))
            let lead = fire.timeIntervalSince(now)
            guard lead > 5 else { return nil }
            let content = UNMutableNotificationContent()
            content.title = localized("Power goes off in %d min", minutes)
            content.body = localized("Queue %@ · %@", queue, PowerStore.span(run))
            content.sound = .default
            return UNNotificationRequest(
                identifier: "\(prefix)\(Int(run.start.timeIntervalSince1970))",
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: lead, repeats: false)
            )
        } : []

        Task {
            let center = UNUserNotificationCenter.current()
            center.delegate = delegate
            let ours = await center.pendingNotificationRequests()
                .map(\.identifier)
                .filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: ours)
            guard !requests.isEmpty else { return }
            // Asked once; macOS remembers the answer, and a no means nothing
            // is scheduled — the notch still warns.
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            for request in requests {
                try? await center.add(request)
            }
        }
    }

    static func cancelAll() {
        reschedule([], queue: "")
    }

    private static func merged(_ outages: [PowerStore.Outage]) -> [PowerStore.Outage] {
        let sorted = outages.sorted { $0.start < $1.start }
        var runs: [PowerStore.Outage] = []
        for outage in sorted {
            if let last = runs.last, last.end >= outage.start {
                runs[runs.count - 1] = PowerStore.Outage(start: last.start, end: max(last.end, outage.end))
            } else {
                runs.append(outage)
            }
        }
        return runs
    }
}

/// Without a delegate macOS keeps a notification quiet while its app is the
/// active one — which Krylo is whenever the panel has just been used.
private final class PresentWhileActive: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
