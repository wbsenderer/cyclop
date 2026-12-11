import AppKit
import Combine
import Foundation

/// Scheduled power cuts for one queue, from Prykarpattyaoblenergo's own API —
/// the one behind svitlo.oe.if.ua.
///
/// A schedule, not a sensor: it says when the power is meant to go and come
/// back. Fetched every five minutes, and at each moment below, while the tab is on the rail, and not
/// at all otherwise, like the currency rates.
///
/// Between fetches nothing ticks. The store wakes at the moments that change
/// what the notch shows — the warning before a cut, the cut, the return —
/// fetches again, so the warning goes out on the operator's word as of that
/// minute, and publishes `now` so the views look again. Also on the Mac
/// waking up: a schedule from before the sleep may be hours old.
@MainActor
final class PowerStore: ObservableObject {
    struct Outage: Identifiable, Equatable {
        let start: Date
        let end: Date
        var id: Date { start }
        var minutes: Int { Int(end.timeIntervalSince(start) / 60) }
    }

    struct Day: Identifiable, Equatable {
        /// Midnight in Kyiv.
        let date: Date
        let outages: [Outage]
        /// "10.12.2026 19:31" — when the operator last confirmed this day.
        let approvedSince: String?
        var id: Date { date }
        var totalMinutes: Int { outages.reduce(0) { $0 + $1.minutes } }
    }

    enum Phase: Equatable {
        /// Nothing loaded yet, or the site never answered.
        case unknown
        /// Power is on; the next scheduled cut, if there is one.
        case on(next: Outage?)
        /// Power is off until the end of this cut, back-to-back cuts merged.
        case off(Outage)
    }

    @Published private(set) var days: [Day] = []
    @Published private(set) var lastFetched: Date?
    @Published private(set) var failed = false
    @Published private(set) var loading = false
    /// A day whose hours were changed after Krylo first saw them, with the
    /// hours it had before the latest change. Kept for as long as the day is
    /// on screen and across launches, like the bot's "previous schedule" —
    /// a note that vanished once glanced at was too easy to miss.
    @Published private(set) var previous: [Date: [Outage]] = [:]
    /// Moves on at the moments that matter; views read the time through it.
    @Published private(set) var now = Date()

    /// Prykarpattyaoblenergo's queues.
    static let queues: [String] = (1...6).flatMap { group in ["\(group).1", "\(group).2"] }

    nonisolated static let timeZone = TimeZone(identifier: "Europe/Kyiv") ?? TimeZone(identifier: "Europe/Kiev") ?? .current

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    private static let signaturesKey = "power.signatures"
    private static let previousKey = "power.previousSignatures"
    /// Every five minutes: the operator has been seen adding a cut three
    /// minutes before it starts. One small JSON request each time.
    private static let refreshEvery: Duration = .seconds(5 * 60)

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        return URLSession(configuration: config)
    }()

    private var poll: Task<Void, Never>?
    private var wake: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    private var wakeWatch: NSObjectProtocol?
    /// Fetches failed in a row. One is often the network not up yet after
    /// sleep, and is retried soon without telling anyone.
    private var failures = 0
    private var configWatch: AnyCancellable?
    private var loadedQueue: String?

    init() {
        // A new queue means a new schedule; a new warning time means new
        // moments to wake at.
        configWatch = ConfigStore.shared.objectWillChange.sink { [weak self] _ in
            let owner = self
            Task { @MainActor in owner?.configChanged() }
        }
    }

    // MARK: - Lifecycle

    func start() {
        guard poll == nil else { return }
        wakeWatch = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            let owner = self
            Task { @MainActor in
                // A moment for the network to come back.
                try? await Task.sleep(for: .seconds(3))
                await owner?.refresh()
            }
        }
        poll = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: Self.refreshEvery)
            }
        }
    }

    func stop() {
        poll?.cancel()
        poll = nil
        wake?.cancel()
        wake = nil
        retry?.cancel()
        retry = nil
        if let wakeWatch {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeWatch)
        }
        wakeWatch = nil
        // A schedule nobody refreshes must not go on warning from the notch,
        // nor from the notification centre.
        days = []
        PowerNotifier.cancelAll()
    }

    func refreshNow() {
        Task { await refresh() }
    }

    private func configChanged() {
        if poll != nil, loadedQueue != ConfigStore.shared.powerQueue {
            days = []
            previous = [:]
            refreshNow()
        }
        scheduleClock()
    }

    // MARK: - Fetch

    func refresh() async {
        let queue = ConfigStore.shared.powerQueue
        guard let url = URL(string: "https://be-svitlo.oe.if.ua/schedule-by-queue?queue=\(queue)") else { return }
        loading = true
        defer { loading = false }
        do {
            var request = URLRequest(url: url)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let api = try JSONDecoder().decode([APIDay].self, from: data)
            apply(api, queue: queue)
            loadedQueue = queue
            PowerNotifier.update(days.flatMap(\.outages), queue: queue, check: .fetched)
            failures = 0
            retry?.cancel()
            retry = nil
            failed = false
            lastFetched = Date()
        } catch {
            // The last good schedule stays on screen; it is still the best
            // guess there is.
            failed = true
            failures += 1
            if failures >= 2, loadedQueue == queue, !days.isEmpty {
                // Still failing: a warning that is due goes out on the
                // schedule as last fetched, saying how old that is.
                PowerNotifier.update(days.flatMap(\.outages), queue: queue, check: .failed(lastGood: lastFetched))
            }
            if retry == nil, poll != nil {
                retry = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(30))
                    if Task.isCancelled { return }
                    self?.retry = nil
                    await self?.refresh()
                }
            }
        }
        now = Date()
        scheduleClock()
    }

    private func apply(_ api: [APIDay], queue: String) {
        let calendar = Self.calendar
        let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: Date())) ?? .distantPast
        var signatures = UserDefaults.standard.dictionary(forKey: Self.signaturesKey) as? [String: String] ?? [:]
        var before = UserDefaults.standard.dictionary(forKey: Self.previousKey) as? [String: String] ?? [:]
        var result: [Day] = []

        for item in api {
            guard let day = Self.parseDate(item.eventDate), day >= yesterday else { continue }
            let outages = (item.queues?[queue] ?? [])
                .compactMap { Self.outage(on: day, from: $0.from, to: $0.to) }
                .sorted { $0.start < $1.start }
            let signature = Self.signature(of: outages)
            let key = "\(queue)|\(item.eventDate)"
            if let old = signatures[key], old != signature {
                before[key] = old
            }
            signatures[key] = signature
            result.append(Day(date: day, outages: outages, approvedSince: item.scheduleApprovedSince))
        }

        // Only days still worth comparing against are remembered.
        let current: ((key: String, value: String)) -> Bool = { entry in
            guard let datePart = entry.key.split(separator: "|").last,
                  let day = Self.parseDate(String(datePart)) else { return false }
            return day >= yesterday
        }
        signatures = signatures.filter(current)
        before = before.filter(current)
        UserDefaults.standard.set(signatures, forKey: Self.signaturesKey)
        UserDefaults.standard.set(before, forKey: Self.previousKey)

        var changed: [Date: [Outage]] = [:]
        for (key, old) in before {
            let parts = key.split(separator: "|")
            guard parts.count == 2, parts[0] == Substring(queue),
                  let day = Self.parseDate(String(parts[1])) else { continue }
            changed[day] = Self.outages(fromSignature: old)
        }
        previous = changed
        days = result.sorted { $0.date < $1.date }
    }

    // MARK: - Reading the schedule

    func day(offset: Int) -> Day? {
        let calendar = Self.calendar
        guard let date = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) else { return nil }
        return days.first { $0.date == date }
    }

    var hasTomorrow: Bool { day(offset: 1) != nil }

    func phase(at time: Date) -> Phase {
        guard !days.isEmpty else { return .unknown }
        let all = days.flatMap(\.outages)
        if let current = all.first(where: { $0.start <= time && time < $0.end }) {
            return .off(Self.merged(current, with: all))
        }
        return .on(next: all.first { $0.start > time })
    }

    /// When the power last came back before `time` — the end of the latest
    /// cut already over — or the start of that day if there was none. The
    /// ring measures the current stretch with power from here.
    func lastReturn(before time: Date) -> Date {
        days.flatMap(\.outages).map(\.end).filter { $0 <= time }.max()
            ?? Self.calendar.startOfDay(for: time)
    }

    /// The cut starting within `minutes` from `time`, if any.
    func upcoming(within minutes: Int, at time: Date) -> Outage? {
        guard case .on(let next?) = phase(at: time) else { return nil }
        let lead = next.start.timeIntervalSince(time)
        return lead > 0 && lead <= TimeInterval(minutes * 60) ? next : nil
    }

    // MARK: - Clock

    /// Sleeps until the next moment the notch should change — a warning
    /// starting, a cut starting, a cut ending — and fetches then. An hour at
    /// most, so a new day is never missed.
    private func scheduleClock() {
        wake?.cancel()
        guard poll != nil else { return }
        let warn = TimeInterval(ConfigStore.shared.powerWarnMinutes * 60)
        let current = Date()
        let marks = days.flatMap(\.outages)
            .flatMap { [$0.start.addingTimeInterval(-warn), $0.start, $0.end] }
            .filter { $0 > current }
        let wait = min(max((marks.min() ?? current.addingTimeInterval(3600)).timeIntervalSince(current), 1), 3600)
        wake = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait + 0.5))
            if Task.isCancelled { return }
            self?.now = Date()
            // Its own task: the next clock set up after the fetch cancels
            // this one, which must not take the request down with it.
            self?.refreshNow()
        }
    }

    // MARK: - Parsing

    /// "10.12.2026" → midnight of that day in Kyiv.
    nonisolated static func parseDate(_ text: String) -> Date? {
        let parts = text.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: parts[2], month: parts[1], day: parts[0]))
    }

    /// "22:00"–"00:00" ends at the next midnight, as does any end not after
    /// its start.
    nonisolated static func outage(on day: Date, from: String, to: String) -> Outage? {
        func minutes(_ text: String) -> Int? {
            let parts = text.split(separator: ":").compactMap { Int($0) }
            return parts.count == 2 ? parts[0] * 60 + parts[1] : nil
        }
        guard let start = minutes(from), var end = minutes(to) else { return nil }
        if end <= start { end += 24 * 60 }
        return Outage(
            start: day.addingTimeInterval(TimeInterval(start * 60)),
            end: day.addingTimeInterval(TimeInterval(end * 60))
        )
    }

    /// A cut running straight into the next one is one cut to whoever waits
    /// for the light.
    private static func merged(_ outage: Outage, with all: [Outage]) -> Outage {
        var end = outage.end
        while let next = all.first(where: { $0.start == end }) {
            end = next.end
        }
        return Outage(start: outage.start, end: end)
    }

    private static func signature(of outages: [Outage]) -> String {
        outages.map { "\(Int($0.start.timeIntervalSince1970))-\(Int($0.end.timeIntervalSince1970))" }
            .joined(separator: ",")
    }

    private static func outages(fromSignature signature: String) -> [Outage] {
        signature.split(separator: ",").compactMap { pair in
            let bounds = pair.split(separator: "-").compactMap { Double($0) }
            guard bounds.count == 2 else { return nil }
            return Outage(start: Date(timeIntervalSince1970: bounds[0]), end: Date(timeIntervalSince1970: bounds[1]))
        }
    }

    // MARK: - Formatting

    static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        formatter.timeZone = timeZone
        return formatter
    }()

    static func span(_ outage: Outage) -> String {
        "\(clock.string(from: outage.start))–\(clock.string(from: outage.end))"
    }
}

/// One day as the API sends it.
private struct APIDay: Decodable {
    struct Interval: Decodable {
        let from: String
        let to: String
        let status: Int?
    }

    let eventDate: String
    let queues: [String: [Interval]]?
    let scheduleApprovedSince: String?
}
