import Foundation
@preconcurrency import UserNotifications

/// One macOS notification before each scheduled cut, as long before as the
/// notch warning ("Warn Before" in Settings).
///
/// Posted by Krylo at the moment, right after asking the operator again —
/// never handed to the system hours ahead. A warning handed over in the
/// morning says the morning's hours: if the schedule changes while Krylo
/// cannot take it back (the Mac asleep, no network, two refreshes racing),
/// it goes off anyway, an hour early and with the wrong hours. The store
/// wakes at each warning time and refreshes, and only then is anything said.
///
/// Besides the usual warning:
/// - a cut starting sooner than the warning time that was never warned about;
/// - a cut already under way that was not in the schedule a refresh ago;
/// - a cut under way whose end moved later;
/// - a cut already warned about that moved to other hours or was dropped —
///   and the warning with the old hours is taken out of Notification Center.
@MainActor
enum PowerNotifier {
    private static let prefix = "krylo.power."
    private static let delegate = PresentWhileActive()

    /// What the schedule handed in has been through.
    enum Check {
        /// Just fetched: the operator's word as of now.
        case fetched
        /// The fetch failed again; the schedule as of `lastGood`. Warnings
        /// still go out — late news is worse — saying how old it is.
        case failed(lastGood: Date?)
    }

    /// Cuts warned about, so a refresh does not warn twice; and the cuts as
    /// last seen, start → end, to notice an extension or a cut that appeared
    /// out of nowhere. Both by "queue|start", kept across launches. The
    /// warned set got a new name when warnings stopped being scheduled ahead:
    /// the old one also holds cuts that were only scheduled, never said.
    private static let warnedKey = "power.postedRuns"
    private static let knownKey = "power.knownRuns"

    /// Says whatever is due now about `outages`. Back-to-back cuts are one
    /// cut and get one warning. Safe to call as often as wanted: each thing
    /// is said once.
    static func update(_ outages: [PowerStore.Outage], queue: String, check: Check) {
        // Running straight from SwiftPM there is no bundle, and the
        // notification center refuses to exist without one.
        guard Bundle.main.bundleIdentifier != nil else { return }
        let enabled = ConfigStore.shared.powerNotify
        let minutes = ConfigStore.shared.powerWarnMinutes
        let runs = merged(outages)

        let now = Date()
        let defaults = UserDefaults.standard
        var warned = Set(defaults.stringArray(forKey: warnedKey) ?? [])
        let known = defaults.dictionary(forKey: knownKey) as? [String: Double] ?? [:]
        // Whether there is a previous schedule of this queue to compare
        // with; on the very first look nothing counts as "changed".
        let comparable = known.keys.contains { $0.hasPrefix("\(queue)|") }
        let fresh: Bool
        let caveat: String
        switch check {
        case .fetched:
            fresh = true
            caveat = ""
        case .failed(let lastGood):
            fresh = false
            caveat = " · " + (lastGood.map {
                localized("schedule not updated since %@", PowerStore.clock.string(from: $0))
            } ?? localized("schedule not updated"))
        }

        var posts: [UNNotificationRequest] = []
        var stale: [String] = []
        var said: Set<String> = []
        for run in enabled ? runs : [] {
            let id = "\(queue)|\(Int(run.start.timeIntervalSince1970))"
            let fire = run.start.addingTimeInterval(-TimeInterval(minutes * 60))
            let span = PowerStore.span(run)

            if fire > now {
                // Not due yet; the store wakes at `fire` and asks again.
                continue
            } else if run.start > now {
                guard !warned.contains(id) else { continue }
                let left = max(1, Int((run.start.timeIntervalSince(now) / 60).rounded(.up)))
                posts.append(request(
                    id: id,
                    title: localized("Power goes off in %d min", left),
                    body: comparable && known[id] == nil && fresh
                        ? localized("Queue %@ · %@ · schedule changed", queue, span)
                        : localized("Queue %@ · %@", queue, span) + caveat
                ))
                warned.insert(id)
                said.insert(id)
            } else if run.end > now, comparable, fresh {
                let end = PowerStore.clock.string(from: run.end)
                if let before = known[id] {
                    // Under way, and now lasts longer than it did.
                    guard run.end.timeIntervalSince1970 > before + 30 else { continue }
                    posts.append(request(
                        id: "\(id)|\(Int(run.end.timeIntervalSince1970))",
                        title: localized("Outage extended until %@", end),
                        body: localized("Queue %@ · %@ · schedule changed", queue, span)
                    ))
                } else if !warned.contains(id) {
                    // Under way, and was not in the schedule a refresh ago.
                    posts.append(request(
                        id: id,
                        title: localized("Power is off until %@", end),
                        body: localized("Queue %@ · %@ · schedule changed", queue, span)
                    ))
                    warned.insert(id)
                }
            }
        }

        // A cut already warned about that the schedule no longer has: moved or
        // dropped. The warning in Notification Center would go on saying the
        // old hours, so it is taken back and the change is said instead.
        if enabled, comparable, fresh {
            let current = Set(runs.map { "\(queue)|\(Int($0.start.timeIntervalSince1970))" })
            for (key, oldEnd) in known where key.hasPrefix("\(queue)|") && !current.contains(key) {
                guard warned.contains(key),
                      let startValue = key.split(separator: "|").last.flatMap({ Double($0) }) else { continue }
                let old = PowerStore.Outage(
                    start: Date(timeIntervalSince1970: startValue),
                    end: Date(timeIntervalSince1970: oldEnd)
                )
                guard old.end > now else { continue }
                stale.append(prefix + key)
                let was = PowerStore.span(old)
                // What took its place: the nearest cut within a few hours.
                let replacement = runs
                    .filter { $0.end > now && abs($0.start.timeIntervalSince(old.start)) < 6 * 3600 }
                    .min { abs($0.start.timeIntervalSince(old.start)) < abs($1.start.timeIntervalSince(old.start)) }
                if let moved = replacement {
                    // Started already, or warned about just now: the branches
                    // above have said so.
                    let movedId = "\(queue)|\(Int(moved.start.timeIntervalSince1970))"
                    guard moved.start > now, !said.contains(movedId) else { continue }
                    posts.append(request(
                        id: "\(key)|moved",
                        title: localized("Outage moved to %@", PowerStore.clock.string(from: moved.start)),
                        body: localized("Queue %@ · %@ · was %@", queue, PowerStore.span(moved), was)
                    ))
                } else {
                    posts.append(request(
                        id: "\(key)|cancelled",
                        title: localized("Outage at %@ cancelled", PowerStore.clock.string(from: old.start)),
                        body: localized("Queue %@ · was %@", queue, was)
                    ))
                }
            }
        }

        // Remember this schedule for the next comparison — only one the
        // operator just confirmed — and forget cuts long over.
        let dayAgo = now.addingTimeInterval(-86_400).timeIntervalSince1970
        if fresh {
            var seen: [String: Double] = known.filter { !$0.key.hasPrefix("\(queue)|") }
            for run in runs {
                seen["\(queue)|\(Int(run.start.timeIntervalSince1970))"] = run.end.timeIntervalSince1970
            }
            defaults.set(seen.filter { $0.value > dayAgo }, forKey: knownKey)
        }
        warned = warned.filter { key in
            guard let start = key.split(separator: "|").last.flatMap({ Double($0) }) else { return false }
            return start > dayAgo
        }
        defaults.set(Array(warned), forKey: warnedKey)

        // Fixed before the task: it must not capture the arrays being built.
        let outgoing = posts
        let outdated = stale
        Task {
            let center = UNUserNotificationCenter.current()
            center.delegate = delegate
            await dropScheduled(center)
            if !outdated.isEmpty {
                center.removeDeliveredNotifications(withIdentifiers: outdated)
            }
            guard enabled else { return }
            // Asked on the first look rather than at the first warning, when
            // a permission prompt would be in the way; macOS remembers the
            // answer, and a no means only the notch warns.
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            for request in outgoing {
                try? await center.add(request)
            }
        }
    }

    /// Builds up to 0.25 handed warnings to the system ahead of time; any
    /// still waiting say a schedule that may have changed since.
    private static func dropScheduled(_ center: UNUserNotificationCenter) async {
        let ours = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(prefix) }
        if !ours.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: ours)
        }
    }

    private static func request(id: String, title: String, body: String) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        return UNNotificationRequest(identifier: "\(prefix)\(id)", content: content, trigger: nil)
    }

    static func cancelAll() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        Task { await dropScheduled(UNUserNotificationCenter.current()) }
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
