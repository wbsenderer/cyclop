import SwiftUI

/// The Inbox: the last days' mail and what is still unread, newest first,
/// one line each. A click opens the message in Mail.
struct MailPane: View {
    @ObservedObject var mail: MailStore
    @ObservedObject var privacy: PrivacyMode

    private var hidden: Bool { privacy.hides(.mail, "mail") }
    @State private var showingAccounts = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch mail.status {
            case .denied:
                notice(
                    symbol: "envelope.badge.shield.half.filled",
                    title: localized("No access to Mail"),
                    text: localized("System Settings → Privacy & Security → Automation → Krylo → Mail"),
                    button: localized("Open Settings")
                ) {
                    open("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
                }
            case .noAccounts:
                notice(
                    symbol: "envelope.open",
                    title: localized("No accounts in Mail"),
                    text: localized("System Settings → Internet Accounts → your account → turn on Mail"),
                    button: localized("Open Internet Accounts")
                ) {
                    open("x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")
                }
            case .failed where mail.messages.isEmpty:
                notice(
                    symbol: "exclamationmark.triangle",
                    title: localized("Mail did not answer"),
                    text: localized("Open Mail once and try again."),
                    button: localized("Open Mail")
                ) {
                    mail.openMailApp()
                }
            case .idle, .loading where mail.messages.isEmpty && mail.accounts.isEmpty:
                Text(localized("Loading mail…"))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
            default:
                if showingAccounts {
                    accountSettings
                } else {
                    toolbar
                    list
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { mail.refreshIfStale() }
    }

    // MARK: - Toolbar

    private var toolbar: some View {
        HStack(spacing: 6) {
            if mail.visibleAccounts.count > 1 {
                chip(localized("All Accounts"), selected: mail.accountFilter == nil) {
                    mail.accountFilter = nil
                }
                ForEach(mail.visibleAccounts) { account in
                    chip(account.shortTitle, selected: mail.accountFilter == account.id, help: account.id) {
                        mail.accountFilter = account.id
                    }
                }
                Rectangle()
                    .fill(Color.white.opacity(0.12))
                    .frame(width: 1, height: 14)
                    .padding(.horizontal, 2)
            }
            chip(localized("Recent"), selected: !mail.unreadOnly) { mail.unreadOnly = false }
            chip(mail.unreadCount > 0 ? localized("Unread · %d", mail.unreadCount) : localized("Unread"),
                 selected: mail.unreadOnly) { mail.unreadOnly = true }
            Spacer(minLength: 6)
            if privacy.covers(.mail) {
                RevealEye(hidden: hidden) { privacy.toggle("mail") }
            }
            Button {
                mail.refreshNow()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
                    .rotationEffect(.degrees(mail.status == .loading ? 360 : 0))
                    .animation(mail.status == .loading ? .linear(duration: 0.8).repeatForever(autoreverses: false) : .default,
                               value: mail.status == .loading)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(localized("Refresh"))
            Button {
                showingAccounts = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 11.5))
                    .foregroundStyle(mail.hiddenAccounts.isEmpty ? Theme.tertiary : Theme.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(localized("Accounts"))
        }
    }

    // MARK: - Accounts

    /// Under the gear: a switch per account. Off keeps it out of the list,
    /// the chips and the count; Mail itself is not touched.
    private var accountSettings: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(localized("Accounts"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button {
                    showingAccounts = false
                } label: {
                    Text(localized("Done"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12)
                        .frame(height: 22)
                        .background(Capsule().fill(Color.white.opacity(0.92)))
                }
                .buttonStyle(.plain)
            }
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(mail.accounts) { account in
                        HStack(spacing: 8) {
                            Image(systemName: "envelope")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.tertiary)
                                .frame(width: 16)
                            Text(verbatim: account.id)
                                .font(.system(size: 12))
                                .foregroundStyle(mail.isShown(account.id) ? Color.white : Theme.tertiary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 8)
                            if account.unread > 0 {
                                Text(localized("%d unread", account.unread))
                                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                                    .foregroundStyle(Theme.tertiary)
                            }
                            Toggle("", isOn: Binding(
                                get: { mail.isShown(account.id) },
                                set: { mail.setShown(account.id, $0) }
                            ))
                            .toggleStyle(NotchToggleStyle())
                            .labelsHidden()
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.surface))
                    }
                }
            }
            Text(localized("Switched-off accounts stay in Mail, Krylo just doesn't show them."))
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.tertiary)
        }
    }

    private func chip(_ title: String, selected: Bool, help: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .lineLimit(1)
                .foregroundStyle(selected ? Color.white : Theme.secondary)
                .padding(.horizontal, 9)
                .frame(height: 20)
                .background(Capsule().fill(selected ? Theme.surfaceHover : Theme.surface))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(help ?? title)
    }

    // MARK: - List

    @ViewBuilder
    private var list: some View {
        let messages = mail.visible
        if messages.isEmpty {
            Text(mail.visibleAccounts.isEmpty
                 ? localized("All accounts are switched off — the gear brings them back")
                 : (mail.unreadOnly ? localized("No unread mail") : localized("No mail in the last days")))
                .font(.system(size: 11))
                .foregroundStyle(Theme.tertiary)
                .padding(.top, 6)
        } else {
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(messages) { message in
                        row(message)
                    }
                }
            }
        }
    }

    /// One line per message, like a mail client's list: who, what, when.
    private func row(_ message: MailStore.Message) -> some View {
        Button {
            mail.open(message)
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(message.read ? Color.clear : Color.accentColor)
                    .frame(width: 6, height: 6)
                SpoilerText(
                    text: message.sender,
                    hidden: hidden,
                    font: .system(size: 11.5, weight: message.read ? .regular : .semibold),
                    color: message.read ? Theme.secondary : Color.white,
                    height: 12,
                    seed: UInt64(bitPattern: Int64(message.id.hashValue)),
                    truncation: .tail
                )
                .frame(width: 150, alignment: .leading)
                SpoilerText(
                    text: message.subject.isEmpty ? localized("No subject") : message.subject,
                    hidden: hidden,
                    font: .system(size: 11),
                    color: message.read ? Theme.tertiary : Theme.secondary,
                    height: 11,
                    seed: UInt64(bitPattern: Int64(message.id.hashValue &+ 1)),
                    truncation: .tail
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: Self.when(message.received))
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.tertiary)
                    .fixedSize()
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(MailRowPress())
        .help(localized("Open in Mail"))
    }

    // MARK: - States

    private func notice(symbol: String, title: String, text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 20))
                .foregroundStyle(Theme.secondary)
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: action) {
                Text(button)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .frame(height: 24)
                    .background(Capsule().fill(Color.white.opacity(0.92)))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .padding(.top, 4)
    }

    private func open(_ address: String) {
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }

    // MARK: - Time

    /// "14:05" today, "Yesterday", then "9 Dec".
    static func when(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return clock.string(from: date) }
        if calendar.isDateInYesterday(date) { return localized("Yesterday") }
        return day.string(from: date)
    }

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let day: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: appLanguage)
        formatter.setLocalizedDateFormatFromTemplate("dMMM")
        return formatter
    }()
}

/// A row that shows the press, and the pointer over it.
private struct MailRowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.12 : 0))
            )
    }
}

/// The unread count beside the tab's title.
struct MailUnreadCounter: View {
    @ObservedObject var mail: MailStore

    var body: some View {
        if mail.unreadCount > 0 {
            Text(localized("%d unread", mail.unreadCount))
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(Theme.tertiary)
        }
    }
}
