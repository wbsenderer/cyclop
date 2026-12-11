import SwiftUI

struct CalendarPane: View {
    @ObservedObject var calendar: CalendarStore
    @ObservedObject var privacy: PrivacyMode
    /// Only the account names under the gear type; the agenda never does.
    @Binding var wantsKeyboard: Bool

    @FocusState private var focusedAccount: String?
    /// Names being typed, committed on Return, on leaving the field and on
    /// Done — not per keystroke: each commit reloads the store, and a reload
    /// under a field mid-word would take the caret with it.
    @State private var aliasDrafts: [String: String] = [:]

    /// One cover for the whole tab rather than one per meeting: the agenda is a
    /// dense list of short rows, and a column of eyes in it would be louder
    /// than the meetings. Times stay legible either way — a time says nothing
    /// on its own, and the countdown in the panel's header shows one anyway.
    private var hidden: Bool { privacy.hides(.calendar, "calendar") }

    /// Which calendars feed the panel, apart from which ones Calendar.app
    /// shows (#36). A button rather than a menu: toggling several calendars
    /// in a row through a menu means reopening it after every click, since a
    /// menu closes on the click that answers it — a view in the tab itself
    /// does not have that problem.
    @State private var showingCalendars = false
    /// Spins the refresh arrow once per press, so the press visibly landed
    /// even when nothing on screen changes.
    @State private var refreshTurns = 0.0
    /// A meeting picked from the list: it takes the left side, Join button
    /// and all, until picked again, the "back" link, or leaving the tab.
    /// A click rather than hovering — a pointer passing over the list on its
    /// way somewhere must not change anything.
    @State private var picked: String?
    /// The account row a dragged account would land above, or "end".
    @State private var accountDropTarget: String?
    /// The account whose name is being typed; the others show as text.
    @State private var editingAccount: String?

    /// How early a meeting's camera shows up in the list.
    private static let joinLead: TimeInterval = 5 * 60

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                switch calendar.access {
                case .notRequested:
                    permissionPrompt
                case .denied:
                    deniedState
                case .granted:
                    if showingCalendars {
                        calendarsList
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            // Only worth a row when there is a choice to make.
                            if calendar.accounts.count > 1 {
                                accountBar
                            }
                            if let shown = focus {
                                agenda(next: shown)
                            } else {
                                emptyState
                            }
                        }
                    }
                }
            }
            if calendar.access == .granted {
                HStack(spacing: 2) {
                    if !showingCalendars { refreshButton }
                    calendarsToggle
                }
            }
        }
    }

    private var refreshButton: some View {
        Button {
            calendar.refreshAll()
            withAnimation(.easeInOut(duration: 0.6)) { refreshTurns += 1 }
        } label: {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.tertiary)
                .rotationEffect(.degrees(refreshTurns * 360))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(localized("Refresh Calendars"))
    }

    /// A gear while browsing the agenda; a filled "Done" pill while the list
    /// is open, so leaving it reads as finishing a choice rather than as
    /// dismissing a popup — even though every tap already applied on its own.
    private var calendarsToggle: some View {
        Button {
            if showingCalendars {
                commitAliases()
                focusedAccount = nil
                wantsKeyboard = false
            }
            showingCalendars.toggle()
        } label: {
            if showingCalendars {
                Text(localized("Done"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Theme.surfaceHover))
            } else {
                Image(systemName: "gearshape")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.tertiary)
                    .frame(width: 22, height: 22)
            }
        }
        .buttonStyle(.plain)
        .help(localized(showingCalendars ? "Done" : "Calendars"))
    }

    /// A checkbox per calendar EventKit knows about, defaulting to whatever
    /// Calendar.app currently shows — a pick made here overrides that
    /// permanently, in either direction, and holds regardless of what the
    /// checkbox in Calendar.app does afterwards. Each tap reloads the agenda
    /// at once, there is nothing here to save.
    private var calendarsList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(localized("Calendars"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.secondary)
                .padding(.trailing, 60)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if !calendar.accounts.isEmpty {
                        accountNames
                    }
                    ForEach(calendar.calendarOptions) { option in
                        Button {
                            calendar.setCalendarShown(!option.isShown, identifier: option.id)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: option.isShown ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 13))
                                    .foregroundStyle(option.isShown ? .white : Theme.tertiary)
                                Text(option.title)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.secondary)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.trailing, 60)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.top, 4)
    }

    // MARK: - Accounts

    /// A name per account: click it to type a new one, which replaces the
    /// name on its chip. Drag a row up or down; the chips above the agenda
    /// follow that order.
    private var accountNames: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(localized("Accounts").uppercased())
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.5)
                .foregroundStyle(Theme.tertiary)
            ForEach(calendar.accounts) { account in
                HStack(spacing: 8) {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 18, height: 24)
                    if editingAccount == account.id {
                        TextField(
                            account.systemTitle,
                            text: Binding(
                                get: { aliasDrafts[account.id] ?? calendar.alias(for: account.id) },
                                set: { aliasDrafts[account.id] = $0 }
                            )
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(.white)
                        .focused($focusedAccount, equals: account.id)
                        .onSubmit {
                            commitAlias(account.id)
                            editingAccount = nil
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Theme.surfaceHover)
                        )
                    } else {
                        // A name, not a field, until clicked: an editable
                        // field takes any text dropped on it, and the account
                        // being dragged is carried as text — it would land in
                        // the field as its identifier instead of moving.
                        let alias = calendar.alias(for: account.id)
                        Text(verbatim: alias.isEmpty ? account.systemTitle : alias)
                            .font(.system(size: 12))
                            .foregroundStyle(alias.isEmpty ? Theme.tertiary : Color.white)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Theme.surface)
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                editingAccount = account.id
                                wantsKeyboard = true
                                // The field exists only from the next pass.
                                DispatchQueue.main.async { focusedAccount = account.id }
                            }
                    }
                }
                .contentShape(Rectangle())
                .draggable(account.id) {
                    Text(verbatim: account.title)
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.black.opacity(0.8)))
                        .foregroundStyle(.white)
                }
                .help(localized("Drag to reorder"))
                .overlay(alignment: .top) { if accountDropTarget == account.id { dropGap } }
                .dropDestination(for: String.self) { items, _ in
                    dropAccount(items, before: account.id)
                } isTargeted: { hovering in
                    hoverAccount(account.id, hovering)
                }
            }
            // The end of the list, to drop an account last.
            Color.clear
                .frame(height: 10)
                .contentShape(Rectangle())
                .overlay(alignment: .top) { if accountDropTarget == "end" { dropGap } }
                .dropDestination(for: String.self) { items, _ in
                    dropAccount(items, before: nil)
                } isTargeted: { hovering in
                    hoverAccount("end", hovering)
                }
            Text(localized("Leave empty to use the name from macOS"))
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.tertiary)
                .padding(.bottom, 4)
        }
        .padding(.trailing, 60)
        .onChange(of: focusedAccount) { previous, current in
            if let previous { commitAlias(previous) }
            if current == nil { editingAccount = nil }
        }
        .onChange(of: wantsKeyboard) { _, wants in
            if !wants {
                focusedAccount = nil
                editingAccount = nil
            }
        }
    }

    private var dropGap: some View {
        Capsule()
            .fill(Color.accentColor)
            .frame(height: 2)
            .offset(y: -4)
            .allowsHitTesting(false)
    }

    private func hoverAccount(_ id: String, _ hovering: Bool) {
        if hovering {
            accountDropTarget = id
        } else if accountDropTarget == id {
            accountDropTarget = nil
        }
    }

    private func dropAccount(_ items: [String], before anchor: String?) -> Bool {
        accountDropTarget = nil
        guard let id = items.first, calendar.accounts.contains(where: { $0.id == id }) else { return false }
        withAnimation(Theme.contentAnimation) {
            calendar.moveAccount(id, before: anchor)
        }
        return true
    }

    private func commitAlias(_ id: String) {
        guard let draft = aliasDrafts[id] else { return }
        calendar.setAlias(draft, for: id)
        aliasDrafts[id] = nil
    }

    private func commitAliases() {
        for id in aliasDrafts.keys { commitAlias(id) }
    }

    /// "All", then one chip per account. Narrowing here narrows everything the
    /// tab shows, the countdown in the header included.
    private var accountBar: some View {
        HStack(spacing: 4) {
            accountChip(id: nil, title: localized("All Accounts"), help: nil)
            ForEach(calendar.accounts) { account in
                accountChip(id: account.id, title: account.shortTitle, help: account.title)
            }
        }
        // Clear of the refresh arrow and the gear in the top-trailing corner.
        .padding(.trailing, 54)
    }

    private func accountChip(id: String?, title: String, help: String?) -> some View {
        let selected = calendar.accountFilter == id
        return Button {
            calendar.accountFilter = id
        } label: {
            Text(verbatim: title)
                .font(.system(size: 10.5, weight: .medium))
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

    // MARK: - Agenda

    /// The meeting on the left: the one picked from the list while it is not
    /// over, otherwise the next one.
    private var focus: CalendarStore.Meeting? {
        if let picked,
           let meeting = calendar.agenda.first(where: { $0.id == picked }),
           meeting.end > calendar.now {
            return meeting
        }
        return calendar.next
    }

    private var isPicked: Bool {
        guard let focus else { return false }
        return focus.id == picked && focus.id != calendar.next?.id
    }

    private func agenda(next: CalendarStore.Meeting) -> some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(Color(next.calendarColor))
                        .frame(width: 7, height: 7)
                    SpoilerText(
                        text: next.title,
                        hidden: hidden,
                        font: .system(size: 16, weight: .semibold),
                        height: 18,
                        seed: UInt64(bitPattern: Int64(next.id.hashValue))
                    )
                    if privacy.covers(.calendar) {
                        RevealEye(hidden: hidden) { privacy.toggle("calendar") }
                    }
                }
                Text(subtitle(for: next))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .padding(.top, 4)
                    .padding(.leading, 14)

                // No title in it: with the agenda covered for privacy it
                // would give the current meeting away.
                if isPicked {
                    Button {
                        picked = nil
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 9, weight: .semibold))
                            Text(localized("Back to Current Meeting"))
                                .font(.system(size: 10.5, weight: .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(Theme.tertiary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)
                    .padding(.leading, 14)
                }

                Spacer(minLength: 10)

                if next.link != nil {
                    Button {
                        calendar.join(next)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "video.fill").font(.system(size: 10))
                            Text(next.provider.map { localized("Join · %@", $0) } ?? localized("Join"))
                                .font(.system(size: 11, weight: .medium))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            Capsule().fill(next.isRunning ? Color.white.opacity(0.92) : Theme.surfaceHover)
                        )
                        .foregroundStyle(next.isRunning ? .black : .white)
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 14)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            rest
        }
        .padding(.top, 4)
        .onDisappear { picked = nil }
    }

    /// Everything after the next meeting, as a column on the right. A meeting
    /// that overlaps `next` in time gets its own Join button — otherwise the
    /// only way in is switching to Calendar, and the whole point of an
    /// overlap is that two meetings are joinable right now, not just one.
    /// So does one starting within five minutes, to join early while
    /// the meeting before it still holds the left. Any other is a click away:
    /// clicking a row puts it on the left with the big button.
    private var rest: some View {
        ScrollView(showsIndicators: false) {
            let groups = Self.byDay(calendar.agenda)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(groups) { group in
                    Text(verbatim: Self.dayTitle(group.day).uppercased())
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(0.5)
                        .foregroundStyle(Theme.tertiary)
                        .padding(.top, group.id == groups.first?.id ? 0 : 6)
                    ForEach(group.meetings) { meeting in
                        row(meeting)
                    }
                }
                if calendar.agenda.count <= 1 {
                    Text("No other meetings this week")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.tertiary)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 230, alignment: .leading)
        // Clears the refresh arrow and the gear in the pane's top-trailing
        // corner (#36) — without this, its first row ran straight under them.
        .padding(.trailing, 50)
    }

    /// Over: dimmed. On or next: lit, the one on the left of the pane.
    /// Later: as before.
    private func row(_ meeting: CalendarStore.Meeting) -> some View {
        let isOver = meeting.end <= calendar.now
        // Lit: the one on the left, whether picked or next.
        let isNext = meeting.id == focus?.id
        return HStack(spacing: 7) {
            // A Button, not a tap gesture: the panel is rarely the key window,
            // and a gesture there misses the first click where a button
            // takes it. The camera stays outside it — a button inside a
            // button would fight over the click.
            Button {
                guard !isOver else { return }
                picked = (picked == meeting.id || meeting.id == calendar.next?.id) ? nil : meeting.id
            } label: {
                HStack(spacing: 7) {
                    Circle()
                        .fill(Color(meeting.calendarColor))
                        .frame(width: 5, height: 5)
                    Text(Self.clock.string(from: meeting.start))
                        .font(.system(size: 10, weight: isNext ? .semibold : .medium).monospacedDigit())
                        .foregroundStyle(isNext ? Color.white : Theme.secondary)
                        .frame(width: 34, alignment: .leading)
                    SpoilerText(
                        text: meeting.title,
                        hidden: hidden,
                        font: .system(size: 10.5, weight: isNext ? .semibold : .regular),
                        color: isNext ? Color.white : Theme.tertiary,
                        height: 11,
                        seed: UInt64(bitPattern: Int64(meeting.id.hashValue))
                    )
                    if meeting.isRunning {
                        Text(localized("now"))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color.green.opacity(0.9))
                    }
                    Spacer(minLength: 4)
                }
                .frame(minHeight: 18)
                .padding(.horizontal, 4)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isNext && isPicked ? Theme.surfaceHover : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPress())
            .disabled(isOver)

            // The camera only where it is wanted now: meetings on right now
            // and one starting within five minutes, to join a little early.
            // Anything later is a click on its row away.
            if !isOver, meeting.link != nil,
               meeting.isRunning || meeting.start.timeIntervalSince(calendar.now) <= Self.joinLead {
                joinButton(for: meeting)
            }
        }
        .opacity(isOver ? 0.4 : 1)
    }


    private struct DayGroup: Identifiable {
        let day: Date
        let meetings: [CalendarStore.Meeting]
        var id: Date { day }
    }

    /// Meetings in their days, days in order.
    private static func byDay(_ meetings: [CalendarStore.Meeting]) -> [DayGroup] {
        let calendar = Foundation.Calendar.current
        var order: [Date] = []
        var groups: [Date: [CalendarStore.Meeting]] = [:]
        for meeting in meetings {
            let day = calendar.startOfDay(for: meeting.start)
            if groups[day] == nil { order.append(day) }
            groups[day, default: []].append(meeting)
        }
        return order.map { DayGroup(day: $0, meetings: groups[$0] ?? []) }
    }

    /// "Today", "Tomorrow", then "Fri, 11 December" — a heading, so capitalised
    /// in either language.
    static func dayTitle(_ day: Date) -> String {
        let calendar = Foundation.Calendar.current
        if calendar.isDateInToday(day) { return localized("Today") }
        if calendar.isDateInTomorrow(day) { return localized("Tomorrow") }
        return shortWeekday.string(from: day).sentenceCased
    }

    private static let shortWeekday: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: appLanguage)
        formatter.setLocalizedDateFormatFromTemplate("EEEdMMMM")
        return formatter
    }()

    /// An icon rather than the label the main button spells out: the row has
    /// room for a timestamp and a once-truncated title already, and "Подключиться"
    /// wrapped onto two lines the one time it was tried at this width.
    private func joinButton(for meeting: CalendarStore.Meeting) -> some View {
        Button {
            calendar.join(meeting)
        } label: {
            Image(systemName: "video.fill")
                .font(.system(size: 10))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Theme.surfaceHover))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(localized("Join"))
    }

    private func subtitle(for meeting: CalendarStore.Meeting) -> String {
        var parts = [Self.day(for: meeting.start)].compactMap { $0 }
        parts.append("\(Self.clock.string(from: meeting.start))–\(Self.clock.string(from: meeting.end))")
        if let provider = meeting.provider { parts.append(provider) }
        return parts.joined(separator: " · ").sentenceCased
    }

    static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let weekday: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: appLanguage)
        formatter.dateFormat = "EEEE, d MMMM"
        return formatter
    }()

    /// Nothing for today — the time alone says it. A word for tomorrow, a full
    /// date for anything further out.
    static func day(for date: Date) -> String? {
        let calendar = Foundation.Calendar.current
        if calendar.isDateInToday(date) { return nil }
        if calendar.isDateInTomorrow(date) { return localized("tomorrow") }
        return weekday.string(from: date)
    }

    /// "Через 12 мин" / "Идёт сейчас" — shown in the panel header, on its own,
    /// so it is a label and starts with a capital in either language.
    static func countdown(to meeting: CalendarStore.Meeting, from now: Date) -> String {
        phrase(to: meeting, from: now).sentenceCased
    }

    /// The wording alone, lower-case as the languages have it. Kept apart from
    /// the capital so the same phrases could stand mid-sentence one day.
    private static func phrase(to meeting: CalendarStore.Meeting, from now: Date) -> String {
        if meeting.isRunning { return localized("now") }
        let minutes = Int((meeting.start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes <= 0 { return localized("any moment") }
        if minutes < 60 { return localized("in %d min", minutes) }
        let hours = minutes / 60
        if hours < 24 {
            let rest = minutes % 60
            return rest == 0 ? localized("in %d h", hours) : localized("in %d h %d min", hours, rest)
        }
        let days = hours / 24
        return days == 1 ? localized("tomorrow") : localized("in %d d", days)
    }

    // MARK: - States

    private var permissionPrompt: some View {
        VStack(spacing: 9) {
            Image(systemName: "calendar")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Theme.tertiary)
            Text("See your next meetings")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.secondary)
            Text("Cyclop needs access to Calendar. It is the only permission\nthe app asks for, and only for this tab.")
                .font(.system(size: 10))
                .foregroundStyle(Theme.tertiary)
                .multilineTextAlignment(.center)
            // Padding and background belong inside the label: with .plain the
            // hit area is the label itself, so decorating the Button from the
            // outside leaves a capsule that only responds on its lettering.
            // "Continue", not "Allow": the granting happens in the system
            // dialog that follows, and App Review reads our own button saying
            // "Allow" as the app pressing for a yes before macOS has asked.
            Button {
                calendar.requestAccess()
            } label: {
                Text("Continue")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Theme.surfaceHover))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var deniedState: some View {
        VStack(spacing: 8) {
            Image(systemName: "calendar.badge.exclamationmark")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Theme.tertiary)
            Text("Calendar access is off")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.secondary)
            Text("Settings → Privacy → Calendars")
                .font(.system(size: 10))
                .foregroundStyle(Theme.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Theme.tertiary)
            Text("No more meetings")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.secondary)
            Text("Nothing on the calendar for the next day")
                .font(.system(size: 10))
                .foregroundStyle(Theme.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A list row that visibly takes the press, so a click that landed is seen
/// to have landed.
private struct RowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.12 : 0))
            )
    }
}
