import AppKit
import Combine

/// The Inbox of Apple Mail, read through Mail's own scripting.
///
/// Krylo holds no password and no token: the accounts live in Mail (turned on
/// under System Settings → Internet Accounts), and macOS asks once whether
/// Krylo may talk to Mail. What comes back — sender, subject, time, read or
/// not — stays in memory, like the clipboard history.
///
/// Mail has to be running to answer. Only opening the tab starts it (hidden,
/// without taking the focus): the background refresh asks only a Mail that
/// is already running. Started every two minutes behind the user's back, it
/// kept popping up in the Dock after every quit.
@MainActor
final class MailStore: ObservableObject {
    struct Account: Identifiable, Equatable {
        /// The first address of the account — unique, unlike Mail's names,
        /// which are "Google" twice for two Google logins.
        let id: String
        let name: String
        let unread: Int

        /// What a chip shows: the address up to the @.
        var shortTitle: String {
            id.split(separator: "@").first.map(String.init) ?? name
        }
    }

    struct Message: Identifiable, Equatable {
        let id: String
        let account: String
        /// The Message-ID header, without its angle brackets.
        let messageID: String
        let received: Date
        var read: Bool
        let sender: String
        let subject: String
    }

    enum Status: Equatable {
        case idle, loading, ready
        /// Automation for Mail was declined.
        case denied
        /// Mail has no account turned on.
        case noAccounts
        case failed
    }

    @Published private(set) var accounts: [Account] = []
    @Published private(set) var messages: [Message] = []
    @Published private(set) var status: Status = .idle
    @Published var accountFilter: String? = UserDefaults.standard.string(forKey: "mail.accountFilter") {
        didSet { UserDefaults.standard.set(accountFilter, forKey: "mail.accountFilter") }
    }
    @Published var unreadOnly: Bool = UserDefaults.standard.bool(forKey: "mail.unreadOnly") {
        didSet { UserDefaults.standard.set(unreadOnly, forKey: "mail.unreadOnly") }
    }
    /// Accounts switched off under the gear: kept out of the list, the chips
    /// and the unread count, so a mailbox one is not on duty for stops
    /// drawing the eye. Mail itself is untouched.
    @Published private(set) var hiddenAccounts: Set<String> =
        Set(UserDefaults.standard.stringArray(forKey: "mail.hiddenAccounts") ?? [])

    private static let bundleID = "com.apple.mail"
    private static let refreshEvery: Duration = .seconds(120)
    private static let queue = DispatchQueue(label: "com.prspkn.krylo.mail", qos: .utility)

    private var poll: Task<Void, Never>?
    private var running = false
    private var lastFetch: Date?

    // MARK: - Lifecycle

    func start() {
        guard poll == nil else { return }
        poll = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh(launching: false)
                try? await Task.sleep(for: Self.refreshEvery)
            }
        }
    }

    func stop() {
        poll?.cancel()
        poll = nil
        messages = []
        accounts = []
        status = .idle
    }

    /// On opening the tab: fresh unless it was fetched a moment ago.
    func refreshIfStale() {
        if let lastFetch, Date().timeIntervalSince(lastFetch) < 20 { return }
        refreshNow()
    }

    /// From the tab itself: the one place Mail may be started for.
    func refreshNow() {
        Task { await refresh(launching: true) }
    }

    // MARK: - Reading

    var visibleAccounts: [Account] { accounts.filter { !hiddenAccounts.contains($0.id) } }

    func isShown(_ id: String) -> Bool { !hiddenAccounts.contains(id) }

    func setShown(_ id: String, _ shown: Bool) {
        if shown { hiddenAccounts.remove(id) } else { hiddenAccounts.insert(id) }
        UserDefaults.standard.set(Array(hiddenAccounts).sorted(), forKey: "mail.hiddenAccounts")
        if !shown, accountFilter == id { accountFilter = nil }
    }

    /// What the list shows: newest first, for the chosen account, all of the
    /// last days or the unread only.
    var visible: [Message] {
        messages
            .filter { !hiddenAccounts.contains($0.account) }
            .filter { accountFilter == nil || $0.account == accountFilter }
            .filter { !unreadOnly || !$0.read }
            .sorted { $0.received > $1.received }
            .prefix(60)
            .map { $0 }
    }

    var unreadCount: Int {
        visibleAccounts
            .filter { accountFilter == nil || $0.id == accountFilter }
            .reduce(0) { $0 + $1.unread }
    }

    /// Opens the message in Mail, and counts it read from here on.
    func open(_ message: Message) {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "<>%/?#"))
        let encoded = message.messageID.addingPercentEncoding(withAllowedCharacters: allowed) ?? message.messageID
        if let url = URL(string: "message://%3C\(encoded)%3E") {
            NSWorkspace.shared.open(url)
        }
        if let index = messages.firstIndex(where: { $0.id == message.id }), !messages[index].read {
            messages[index].read = true
            if let a = accounts.firstIndex(where: { $0.id == message.account }) {
                let old = accounts[a]
                accounts[a] = Account(id: old.id, name: old.name, unread: max(0, old.unread - 1))
            }
        }
    }

    func openMailApp() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    // MARK: - Fetch

    private func refresh(launching: Bool) async {
        guard !running else { return }
        let mailRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty
        // Quit by the user: leave it quit, keep what was read last.
        if !mailRunning && !launching { return }
        running = true
        defer { running = false }
        if status != .ready { status = .loading }

        if !mailRunning {
            launchHidden()
            // Mail answers scripts only once it has opened its accounts.
            try? await Task.sleep(for: .seconds(4))
        }

        let result = await Self.run(Self.script)
        lastFetch = Date()
        switch result {
        case .success(let text):
            let parsed = Self.parse(text)
            accounts = parsed.accounts
            messages = parsed.messages
            status = parsed.accounts.isEmpty ? .noAccounts : .ready
            if let accountFilter, !accounts.contains(where: { $0.id == accountFilter }) {
                self.accountFilter = nil
            }
        case .failure(let code):
            // -1743: the user said no to automating Mail.
            status = code == -1743 ? .denied : (status == .ready ? .ready : .failed)
        }
    }

    private func launchHidden() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.hides = true
        NSWorkspace.shared.openApplication(at: url, configuration: config)
    }

    private enum Outcome: Sendable {
        case success(String)
        case failure(Int)
    }

    private static func run(_ source: String) async -> Outcome {
        await withCheckedContinuation { continuation in
            queue.async {
                var error: NSDictionary?
                let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
                if let error {
                    let code = (error[NSAppleScript.errorNumber] as? Int) ?? -1
                    NSLog("Krylo: Mail script error \(code): \(error[NSAppleScript.errorMessage] ?? "")")
                    continuation.resume(returning: .failure(code))
                } else {
                    continuation.resume(returning: .success(result?.stringValue ?? ""))
                }
            }
        }
    }

    // MARK: - Script

    /// One pass over every enabled account's Inbox: the account line, then a
    /// line per message received in the last three days or still unread from
    /// the last two weeks. Each property is fetched for all messages at once —
    /// one request per property rather than per message. Fields are split by
    /// ASCII 31, records by 30: neither appears in a subject.
    private static let script = """
    set fs to (ASCII character 31)
    set rs to (ASCII character 30)
    set out to ""
    tell application "Mail"
        set nowDate to current date
        set recentCut to nowDate - (3 * days)
        set unreadCut to nowDate - (14 * days)
        repeat with acct in (every account whose enabled is true)
            set acctName to name of acct
            set acctID to acctName
            try
                set addrs to email addresses of acct
                if (count of addrs) > 0 then set acctID to item 1 of addrs
            end try
            set mb to missing value
            repeat with boxName in {"INBOX", "Inbox", "Входящие"}
                try
                    set mb to mailbox (boxName as text) of acct
                    exit repeat
                end try
            end repeat
            if mb is not missing value then
                set out to out & "A" & fs & acctID & fs & acctName & fs & (unread count of mb) & rs
                set n to count of (messages of mb whose (date received > recentCut) or (read status is false and date received > unreadCut))
                if n > 0 then
                    set subs to subject of (messages of mb whose (date received > recentCut) or (read status is false and date received > unreadCut))
                    set snds to sender of (messages of mb whose (date received > recentCut) or (read status is false and date received > unreadCut))
                    set dts to date received of (messages of mb whose (date received > recentCut) or (read status is false and date received > unreadCut))
                    set rds to read status of (messages of mb whose (date received > recentCut) or (read status is false and date received > unreadCut))
                    set mids to message id of (messages of mb whose (date received > recentCut) or (read status is false and date received > unreadCut))
                    set m to count of mids
                    if (count of subs) < m then set m to count of subs
                    if (count of dts) < m then set m to count of dts
                    repeat with i from 1 to m
                        set s to item i of subs
                        if s is missing value then set s to ""
                        set out to out & "M" & fs & acctID & fs & (item i of mids) & fs & ((nowDate - (item i of dts)) as integer) & fs & (item i of rds) & fs & (item i of snds) & fs & s & rs
                    end repeat
                end if
            end if
        end repeat
    end tell
    return out
    """

    private static func parse(_ text: String) -> (accounts: [Account], messages: [Message]) {
        let now = Date()
        var accounts: [Account] = []
        var messages: [Message] = []
        var seen = Set<String>()
        for record in text.split(separator: "\u{1E}", omittingEmptySubsequences: true) {
            let fields = record.split(separator: "\u{1F}", omittingEmptySubsequences: false).map(String.init)
            switch fields.first {
            case "A"? where fields.count >= 4:
                accounts.append(Account(id: fields[1], name: fields[2], unread: Int(fields[3]) ?? 0))
            case "M"? where fields.count >= 7:
                let id = "\(fields[1])|\(fields[2])"
                guard seen.insert(id).inserted else { continue }
                messages.append(Message(
                    id: id,
                    account: fields[1],
                    messageID: fields[2],
                    received: now.addingTimeInterval(-(Double(fields[3]) ?? 0)),
                    read: fields[4] == "true",
                    sender: Self.displayName(fields[5]),
                    // A subject may itself hold a separator-free newline.
                    subject: fields[6...].joined(separator: " ")
                        .replacingOccurrences(of: "\n", with: " ")
                ))
            default:
                continue
            }
        }
        return (accounts, messages)
    }

    /// "Jane Doe <jane@example.com>" → "Jane Doe"; a bare address stays.
    private static func displayName(_ raw: String) -> String {
        guard let open = raw.firstIndex(of: "<") else { return raw }
        let name = raw[..<open].trimmingCharacters(in: CharacterSet(charactersIn: " \""))
        if !name.isEmpty { return name }
        return raw[raw.index(after: open)...].trimmingCharacters(in: CharacterSet(charactersIn: "<> "))
    }
}
