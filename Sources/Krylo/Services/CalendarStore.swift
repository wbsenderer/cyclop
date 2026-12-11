import AppKit
import EventKit

/// Today's meetings, and the link that joins the next one.
///
/// Access is requested only when the user first opens the calendar tab: it is
/// the one permission Cyclop needs at all, and nobody should be asked for it
/// just because the app launched.
@MainActor
final class CalendarStore: ObservableObject {
    enum Access {
        case notRequested
        case granted
        case denied
    }

    struct Meeting: Identifiable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let calendarColor: NSColor
        let link: URL?
        let provider: String?
        /// The account the calendar belongs to — a Google login, iCloud,
        /// Exchange — as EventKit names it.
        let accountID: String

        var isRunning: Bool {
            let now = Date()
            return start <= now && now < end
        }

        func overlaps(_ other: Meeting) -> Bool {
            start < other.end && end > other.start
        }
    }

    /// One calendar as the picker in the status-bar menu shows it (#36).
    struct CalendarOption: Identifiable {
        let id: String
        let title: String
        let isShown: Bool
    }

    /// One account with calendars in the panel, for the switcher above the
    /// agenda.
    struct Account: Identifiable, Equatable {
        let id: String
        /// The name given in the panel, or else what macOS calls it.
        let title: String
        /// What macOS calls it: usually the address for Google, "iCloud" for
        /// Apple's own — or a stale "Google" when a rename in System Settings
        /// never reached the calendar store, which is why `title` can differ.
        let systemTitle: String

        /// The part before "@" — two addresses at the same provider differ
        /// there, and the chip has room for little else.
        var shortTitle: String {
            title.split(separator: "@", maxSplits: 1).first.map(String.init) ?? title
        }
    }

    @Published private(set) var access: Access = .notRequested
    /// Every meeting of every shown calendar; `visibleMeetings` applies the
    /// account switch on top.
    @Published private(set) var meetings: [Meeting] = []
    /// Accounts that have at least one shown calendar, in name order.
    @Published private(set) var accounts: [Account] = []
    /// The account the agenda is narrowed to; nil for all of them. Kept across
    /// launches: which account one looks at tends to be a habit, not a mood.
    @Published var accountFilter: String? = UserDefaults.standard.string(forKey: CalendarStore.accountFilterKey) {
        didSet { UserDefaults.standard.set(accountFilter, forKey: Self.accountFilterKey) }
    }

    private static let accountFilterKey = "calendar.accountFilter"

    /// The meetings the panel shows: all of them, or one account's.
    var visibleMeetings: [Meeting] {
        guard let accountFilter else { return meetings }
        return meetings.filter { $0.accountID == accountFilter }
    }
    /// Recomputed on a timer so the countdown in the header stays honest.
    @Published private(set) var now = Date()

    private let store = EKEventStore()
    private var timer: Timer?
    private var observer: Any?
    /// Whether the panel is open. The half-minute tick serves eyes only — it
    /// keeps the countdown honest and drops meetings as they end — so it runs
    /// exactly while there are eyes.
    private var isActive = false
    /// A day-long horizon leaves the tab empty every evening, which is exactly
    /// when one wonders what tomorrow looks like. A week is still glanceable
    /// because only the next meeting gets the large treatment.
    private let horizon: TimeInterval = 7 * 24 * 3600

    var next: Meeting? {
        visibleMeetings.first { $0.end > Date() }
    }

    /// The list on the right: the whole of today — what is over, what is on,
    /// what is next — then the rest of the week.
    var agenda: [Meeting] {
        visibleMeetings
    }

    /// The day `meetings` was loaded for. Past meetings of today stay in the
    /// list on purpose, so the morning has to be dropped once the day turns.
    private var loadedDay = Foundation.Calendar.current.startOfDay(for: Date())

    // MARK: - Lifecycle

    func start() {
        access = Self.currentAccess()
        guard access == .granted else { return }
        observe()
        reload()
    }

    func stop() {
        stopTimer()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    /// Panel opened or closed. Opening refreshes at once — the countdown must
    /// be right on the first frame, not thirty seconds in — and starts the
    /// tick; closing stops it. Meetings still change while the panel is
    /// closed, but `EKEventStoreChanged` covers that without a clock.
    func setActive(_ active: Bool) {
        isActive = active
        guard active else { return stopTimer() }
        guard access == .granted else { return }
        tick()
        startTimer()
    }

    /// Called when the calendar tab is shown. Never prompts — it only notices
    /// that access was granted elsewhere, or since last launch.
    func refreshAccess() {
        access = Self.currentAccess()
        guard access == .granted else { return }
        observe()
        // An account renamed in System Settings does not raise
        // `EKEventStoreChanged`; asking on the way into the tab picks it up.
        store.refreshSourcesIfNecessary()
        reload()
        if isActive { startTimer() }
    }

    /// Prompts. Only ever called from the button the user presses.
    func requestAccess() {
        guard Self.currentAccess() == .notRequested else {
            refreshAccess()
            return
        }
        // EventKit replies on an XPC queue.  This must remain a nonisolated
        // callback; the Task performs the only hop back to the main actor.
        store.requestFullAccessToEvents { @Sendable [weak self] granted, _ in
            Task { @MainActor in
                guard let self else { return }
                self.access = granted ? .granted : .denied
                guard granted else { return }
                self.observe()
                self.reload()
                if self.isActive { self.startTimer() }
            }
        }
    }

    private static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return .granted
        case .notDetermined: return .notRequested
        default: return .denied
        }
    }

    /// Calendars unchecked in Calendar.app's sidebar. EventKit has no public
    /// notion of this at all — "shown or not" is Calendar.app's own UI state,
    /// not calendar data, so it lives in Calendar.app's preferences instead.
    /// The identifiers there are the same ones EventKit hands out: Calendar.app
    /// and EventKit both read the same underlying calendar store.
    private static func hiddenCalendarIdentifiers() -> Set<String> {
        let stored = CFPreferencesCopyAppValue(
            "DisabledCalendars" as CFString, "com.apple.iCal" as CFString
        )
        // No key at all is the ordinary case — it means nothing is hidden.
        guard let stored else { return [] }

        // A key that is present but no longer shaped the way we read it is the
        // case worth saying out loud. This is Calendar.app's own storage, not an
        // API with a contract: the day it is restructured, this function starts
        // returning an empty set, which is indistinguishable from "nothing is
        // hidden" and quietly puts the hidden calendars back on screen. Nobody
        // files that as a bug — they just see meetings that are not theirs.
        guard let disabled = stored as? [String: [String]] else {
            NSLog("Cyclop: com.apple.iCal DisabledCalendars is no longer [String: [String]] — hidden calendars will be shown again")
            return []
        }
        return Set(disabled.values.flatMap { $0 })
    }

    private func observe() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    private func startTimer() {
        guard timer == nil else { return }
        // Half a minute is enough for a countdown shown in whole minutes, and
        // the generous tolerance lets the system fold the wake-up into others.
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        now = Date()
        // Finished meetings of today stay — the list shows the whole day —
        // but yesterday's go once midnight has passed.
        if !Foundation.Calendar.current.isDate(loadedDay, inSameDayAs: now) {
            reload()
        }
    }

    // MARK: - Loading

    func reload() {
        guard access == .granted else { return }
        let hidden = Self.hiddenCalendarIdentifiers()
        let calendars = store.calendars(for: .event)
            .filter { CalendarVisibility.isShown($0.calendarIdentifier, hiddenInSystem: hidden) }
        // EventKit treats an empty array the same as nil — "no restriction",
        // not "restrict to nothing" — so unchecking every calendar has to be
        // handled before it ever reaches the predicate, or it would silently
        // show everything, the one outcome the checkbox promised not to.
        // Named after the calendars actually shown, so an account whose every
        // calendar is unticked does not leave an empty chip behind.
        var seen = Set<String>()
        accounts = calendars
            .compactMap { calendar -> Account? in
                guard let source = calendar.source, seen.insert(source.sourceIdentifier).inserted else { return nil }
                let alias = Self.aliases[source.sourceIdentifier] ?? ""
                return Account(
                    id: source.sourceIdentifier,
                    title: alias.isEmpty ? source.title : alias,
                    systemTitle: source.title
                )
            }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        accounts = Self.ordered(accounts)
        if let accountFilter, !accounts.contains(where: { $0.id == accountFilter }) {
            self.accountFilter = nil
        }

        guard !calendars.isEmpty else {
            meetings = []
            now = Date()
            return
        }
        // From the start of today, not from now: the morning's meetings are
        // part of the day the list shows, greyed out once they are over.
        let start = Foundation.Calendar.current.startOfDay(for: Date())
        loadedDay = start
        let predicate = store.predicateForEvents(
            withStart: start,
            end: Date().addingTimeInterval(horizon),
            calendars: calendars
        )
        meetings = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.status != .canceled }
            .sorted { $0.startDate < $1.startDate }
            .map { event in
                let link = MeetingLink.find(in: event)
                return Meeting(
                    // Per occurrence. A repeating meeting's occurrences all
                    // share one eventIdentifier, so "Retention, daily" on
                    // Monday was the same row as today's: picking it picked
                    // today's, and the list held duplicate ids.
                    id: "\(event.eventIdentifier ?? event.title ?? "")|\(Int(event.startDate.timeIntervalSince1970))",
                    title: event.title ?? localized("Untitled"),
                    start: event.startDate,
                    end: event.endDate,
                    calendarColor: event.calendar.color ?? .systemBlue,
                    link: link,
                    provider: link.flatMap(MeetingLink.provider),
                    accountID: event.calendar.source?.sourceIdentifier ?? ""
                )
            }
        now = Date()
    }

    /// Calendars for the status-bar picker (#36), each labelled with the pick
    /// already in effect. Empty until access is granted — the menu checks
    /// that separately and shows a hint instead.
    var calendarOptions: [CalendarOption] {
        guard access == .granted else { return [] }
        let hidden = Self.hiddenCalendarIdentifiers()
        return store.calendars(for: .event)
            .sorted { $0.title < $1.title }
            .map { calendar in
                CalendarOption(
                    id: calendar.calendarIdentifier,
                    title: calendar.title,
                    isShown: CalendarVisibility.isShown(calendar.calendarIdentifier, hiddenInSystem: hidden)
                )
            }
    }

    /// Flips one calendar's pick and reloads at once: the menu that changed
    /// it closes right after, so the panel has to already be showing the
    /// new answer by then.
    func setCalendarShown(_ shown: Bool, identifier: String) {
        CalendarVisibility.setShown(shown, for: identifier)
        reload()
    }

    // MARK: - Account order

    private static let orderKey = "calendar.accountOrder"

    /// The order dragged in the panel, by source identifier. Accounts it does
    /// not mention — one added since — follow, alphabetically as before.
    private static func ordered(_ accounts: [Account]) -> [Account] {
        let order = UserDefaults.standard.stringArray(forKey: orderKey) ?? []
        guard !order.isEmpty else { return accounts }
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return accounts.enumerated().sorted { a, b in
            switch (rank[a.element.id], rank[b.element.id]) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return a.offset < b.offset
            }
        }.map(\.element)
    }

    /// Puts an account before `anchor`, or last; the chips follow.
    func moveAccount(_ id: String, before anchor: String?) {
        guard id != anchor, let moving = accounts.first(where: { $0.id == id }) else { return }
        var list = accounts.filter { $0.id != id }
        let index = anchor.flatMap { a in list.firstIndex { $0.id == a } } ?? list.count
        list.insert(moving, at: index)
        guard list != accounts else { return }
        accounts = list
        UserDefaults.standard.set(list.map(\.id), forKey: Self.orderKey)
    }

    // MARK: - Account names

    private static let aliasesKey = "calendar.accountAliases"

    /// Names given to accounts in the panel, by source identifier.
    private static var aliases: [String: String] {
        UserDefaults.standard.dictionary(forKey: aliasesKey) as? [String: String] ?? [:]
    }

    func alias(for accountID: String) -> String {
        Self.aliases[accountID] ?? ""
    }

    /// Empty puts the account back on the name macOS gives it.
    func setAlias(_ alias: String, for accountID: String) {
        let trimmed = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        var all = Self.aliases
        guard all[accountID, default: ""] != trimmed else { return }
        all[accountID] = trimmed.isEmpty ? nil : trimmed
        UserDefaults.standard.set(all, forKey: Self.aliasesKey)
        reload()
    }

    /// The refresh button: re-reads accounts and calendars from scratch.
    ///
    /// EventKit hands out what it cached when the store was opened, and a
    /// renamed account, a calendar added on the phone a minute ago or a
    /// subscription that just synced can sit behind that cache for a while.
    /// `reset` drops it; nothing is lost, the panel never edits events.
    func refreshAll() {
        guard access == .granted else { return refreshAccess() }
        store.refreshSourcesIfNecessary()
        store.reset()
        reload()
    }

    func join(_ meeting: Meeting) {
        // Checked a second time, at the point of opening. The link comes out
        // of an event, and an event can be sent by anyone: a calendar
        // invitation needs no acquaintance, only an address.
        guard let link = meeting.link, MeetingLink.isJoinable(link) else { return }
        NSWorkspace.shared.open(link)
    }

    func openCalendarApp() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
    }
}

/// Whether the panel shows a calendar, kept apart from whether Calendar.app
/// does (#36). A calendar Cyclop has never been asked about takes the answer
/// `hiddenCalendarIdentifiers()` already gives, so nothing changes for anyone
/// who never opens the picker — but once picked here, that pick holds
/// regardless of what the checkbox in Calendar.app does afterwards. Hiding a
/// calendar there and hiding it in the panel over the notch are different
/// intents: someone might keep a noisy shared calendar checked in Calendar
/// itself, for availability, while wanting only their own meetings in the
/// glance the panel gives.
enum CalendarVisibility {
    private static let key = "calendarVisibilityOverrides"

    private static var overrides: [String: Bool] {
        get { UserDefaults.standard.dictionary(forKey: key) as? [String: Bool] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    static func isShown(_ identifier: String, hiddenInSystem: Set<String>) -> Bool {
        overrides[identifier] ?? !hiddenInSystem.contains(identifier)
    }

    static func setShown(_ shown: Bool, for identifier: String) {
        var current = overrides
        current[identifier] = shown
        overrides = current
    }
}

/// Finds the video call in an event. Providers put the link wherever they like:
/// Google Meet in the notes, Zoom often in the location, Teams in both.
///
/// Only links to the known hosts are ever returned, and only over https. An
/// event is not the user's own text: anyone who knows the address can put one
/// in the calendar, and whatever it carries would otherwise arrive as a button
/// that says "Join" and opens it. A meeting with an unrecognised link keeps its
/// row and loses the button — the link is still in the event, one click away in
/// Calendar, where it looks like what it is.
enum MeetingLink {
    private static let hosts = [
        "meet.google.com": "Google Meet",
        "zoom.us": "Zoom",
        "teams.microsoft.com": "Teams",
        "teams.live.com": "Teams",
        "webex.com": "Webex",
        "whereby.com": "Whereby",
        "meet.jit.si": "Jitsi",
        "discord.gg": "Discord",
        "telemost.yandex.ru": "Телемост",
    ]

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func find(in event: EKEvent) -> URL? {
        let haystacks = [event.location, event.notes, event.url?.absoluteString].compactMap { $0 }
        for text in haystacks {
            if let url = firstKnownLink(in: text) { return url }
        }
        return nil
    }

    /// Everything the join button is allowed to open.
    static func isJoinable(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && provider(for: url) != nil
    }

    private static func firstKnownLink(in text: String) -> URL? {
        guard let detector else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        for match in detector.matches(in: text, range: range) {
            guard let url = match.url,
                  url.scheme?.lowercased() == "https",
                  let host = url.host?.lowercased() else { continue }
            if hosts.keys.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) { return url }
        }
        return nil
    }

    static func provider(for url: URL) -> String? {
        guard let host = url.host?.lowercased() else { return nil }
        return hosts.first { host == $0.key || host.hasSuffix(".\($0.key)") }?.value
    }
}
