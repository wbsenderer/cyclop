import Foundation
@preconcurrency import UserNotifications

/// One macOS notification before each scheduled cut, as long before as the
/// notch warning ("Warn Before" in Settings).
///
/// Handed to the system in advance rather than posted at the moment, so it
/// arrives on time even while the app is busy, asleep in a sleeping Mac's
/// timers, or quit. Every refresh replaces the whole set, so a changed
/// schedule never leaves a warning for a cut that is no longer there.
///
/// The operator also changes the schedule at the last minute — a cut added
/// three minutes before it starts, one already under way stretched by an
/// hour. Those get a notification at once, since the usual one would have
/// been due in the past:
/// - a cut starting sooner than the warning time that was never warned about;
/// - a cut already under way that was not in the schedule a refresh ago;
/// - a cut under way whose end moved later;
/// - a cut already warned about that moved to other hours or was dropped —
///   and the warning with the old hours is taken out of Notification Center.
@MainActor
enum PowerNotifier {
    private static let prefix = "krylo.power."
    private static let delegate = PresentWhileActive()
    private static var lastKey: String?

    /// Cuts warned about (scheduled or posted), so a refresh does not warn
    /// twice; and the cuts as last seen, start → end, to notice an
    /// extension or a cut that appeared out of nowhere. Both by
    /// "queue|start", kept across launches.
    private static let warnedKey = "power.warnedRuns"
    private static let knownKey = "power.knownRuns"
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
        let defaults = UserDefaults.standard
        var warned = Set(defaults.stringArray(forKey: warnedKey) ?? [])
        let known = defaults.dictionary(forKey: knownKey) as? [String: Double] ?? [:]
        // Whether there is a previous schedule of this queue to compare
        // with; on the very first look nothing counts as "changed".
        let comparable = known.keys.contains { $0.hasPrefix("\(queue)|") }

        var requests: [UNNotificationRequest] = []
        var urgent: [UNNotificationRequest] = []
        for run in enabled ? runs : [] {
            let id = "\(queue)|\(Int(run.start.timeIntervalSince1970))"
            let fire = run.start.addingTimeInterval(-TimeInterval(minutes * 60))
            let lead = fire.timeIntervalSince(now)
            let span = PowerStore.span(run)

            if lead > 5 {
                // The usual case: due well ahead, handed to the system.
                requests.append(request(
                    id: id,
                    title: localized("Power goes off in %d min", minutes),
                    body: localized("Queue %@ · %@", queue, span),
                    after: lead
                ))
                warned.insert(id)
            } else if run.start > now {
                // Starts sooner than the warning time, and nobody said so.
                guard !warned.contains(id) else { continue }
                let left = max(1, Int((run.start.timeIntervalSince(now) / 60).rounded(.up)))
                urgent.append(request(
                    id: id,
                    title: localized("Power goes off in %d min", left),
                    body: comparable && known[id] == nil
                        ? localized("Queue %@ · %@ · schedule changed", queue, span)
                        : localized("Queue %@ · %@", queue, span),
                    after: nil
                ))
                warned.insert(id)
            } else if run.end > now, comparable {
                let end = PowerStore.clock.string(from: run.end)
                if let before = known[id] {
                    // Under way, and now lasts longer than it did.
                    guard run.end.timeIntervalSince1970 > before + 30 else { continue }
                    urgent.append(request(
                        id: "\(id)|\(Int(run.end.timeIntervalSince1970))",
                        title: localized("Outage extended until %@", end),
                        body: localized("Queue %@ · %@ · schedule changed", queue, span),
                        after: nil
                    ))
                } else if !warned.contains(id) {
                    // Under way, and was not in the schedule a refresh ago.
                    urgent.append(request(
                        id: id,
                        title: localized("Power is off until %@", end),
                        body: localized("Queue %@ · %@ · schedule changed", queue, span),
                        after: nil
                    ))
                    warned.insert(id)
                }
            }
        }

        // A cut already warned about that the schedule no longer has: moved or
        // dropped. The warning in Notification Center would go on saying the
        // old hours, so it is taken back and the change is said instead.
        var stale: [String] = []
        if enabled, comparable {
            let current = Set(runs.map { "\(queue)|\(Int($0.start.timeIntervalSince1970))" })
            for (key, oldEnd) in known where key.hasPrefix("\(queue)|") && !current.contains(key) {
                guard warned.contains(key),
                      let startValue = key.split(separator: "|").last.flatMap({ Double($0) }) else { continue }
                let old = PowerStore.Outage(
                    start: Date(timeIntervalSince1970: startValue),
                    end: Date(timeIntervalSince1970: oldEnd)
                )
                // Only one whose warning has actually gone out, and not over.
                guard old.start.addingTimeInterval(-TimeInterval(minutes * 60)) <= now, old.end > now else { continue }
                stale.append(prefix + key)
                let was = PowerStore.span(old)
                // What took its place: the nearest cut within a few hours.
                let replacement = runs
                    .filter { $0.end > now && abs($0.start.timeIntervalSince(old.start)) < 6 * 3600 }
                    .min { abs($0.start.timeIntervalSince(old.start)) < abs($1.start.timeIntervalSince(old.start)) }
                if let moved = replacement {
                    // Started already: the branches above have said so.
                    guard moved.start > now else { continue }
                    urgent.append(request(
                        id: "\(key)|moved",
                        title: localized("Outage moved to %@", PowerStore.clock.string(from: moved.start)),
                        body: localized("Queue %@ · %@ · was %@", queue, PowerStore.span(moved), was),
                        after: nil
                    ))
                } else {
                    urgent.append(request(
                        id: "\(key)|cancelled",
                        title: localized("Outage at %@ cancelled", PowerStore.clock.string(from: old.start)),
                        body: localized("Queue %@ · was %@", queue, was),
                        after: nil
                    ))
                }
            }
        }

        // Remember this schedule for the next comparison, and forget warnings
        // about cuts long over.
        var seen: [String: Double] = known.filter { !$0.key.hasPrefix("\(queue)|") }
        for run in runs {
            seen["\(queue)|\(Int(run.start.timeIntervalSince1970))"] = run.end.timeIntervalSince1970
        }
        let dayAgo = now.addingTimeInterval(-86_400).timeIntervalSince1970
        seen = seen.filter { $0.value > dayAgo }
        warned = warned.filter { key in
            guard let start = key.split(separator: "|").last.flatMap({ Double($0) }) else { return false }
            return start > dayAgo
        }
        defaults.set(seen, forKey: knownKey)
        defaults.set(Array(warned), forKey: warnedKey)

        // Fixed before the task: it must not capture the arrays being built.
        let pending = urgent + requests
        let outdated = stale
        Task {
            let center = UNUserNotificationCenter.current()
            center.delegate = delegate
            let ours = await center.pendingNotificationRequests()
                .map(\.identifier)
                .filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: ours)
            if !outdated.isEmpty {
                center.removeDeliveredNotifications(withIdentifiers: outdated)
            }
            guard !pending.isEmpty else { return }
            // Asked once; macOS remembers the answer, and a no means nothing
            // is scheduled — the notch still warns.
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            for request in pending {
                try? await center.add(request)
            }
        }
    }

    /// `after` nil delivers at once.
    private static func request(id: String, title: String, body: String, after: TimeInterval?) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        return UNNotificationRequest(
            identifier: "\(prefix)\(id)",
            content: content,
            trigger: after.map { UNTimeIntervalNotificationTrigger(timeInterval: $0, repeats: false) }
        )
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
