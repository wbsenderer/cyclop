import Carbon.HIToolbox
import SwiftUI

/// Settings → Tabs: both rails side by side, as they stand in the panel.
/// Drag a row to reorder it, or across to the other rail; the switch hides a
/// tab without losing its place. The number is the ⌥-key that opens it.
struct RailOrderEditor: View {
    @ObservedObject var vm: NotchViewModel
    @ObservedObject private var config = ConfigStore.shared
    /// The row (or a rail's end) a drag is hovering over, to draw the gap.
    @State private var target: String?

    private typealias Tab = NotchViewModel.Tab

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                rail(localized("Left Rail"), right: false, tabs: vm.railOrder.left)
                rail(localized("Right Rail"), right: true, tabs: vm.railOrder.right)
            }
            HStack(spacing: 8) {
                Text(localized("Drag to reorder or move to the other rail"))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.tertiary)
                Spacer(minLength: 8)
                if vm.railOrder != .builtIn {
                    Button(localized("Reset Order")) { vm.resetRailOrder() }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private func rail(_ title: String, right: Bool, tabs: [Tab]) -> some View {
        let endID = right ? "end.right" : "end.left"
        return VStack(alignment: .leading, spacing: 1) {
            Text(title.uppercased())
                .font(.system(size: 8.5, weight: .semibold))
                .tracking(0.5)
                .foregroundStyle(Theme.tertiary)
                .padding(.leading, 6)
                .padding(.bottom, 2)
            ForEach(tabs) { tab in
                row(tab, right: right)
            }
            // The end of the rail, so a tab can be dropped last — or onto a
            // rail that has been emptied.
            Color.clear
                .frame(height: tabs.isEmpty ? 40 : 16)
                .contentShape(Rectangle())
                .overlay(alignment: .top) { if target == endID { gap } }
                .dropDestination(for: String.self) { items, _ in
                    drop(items, right: right, before: nil)
                } isTargeted: { hovering in
                    hover(endID, hovering)
                }
        }
        .padding(4)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Theme.surface)
        )
    }

    private func row(_ tab: Tab, right: Bool) -> some View {
        let visible = vm.isVisible(tab)
        return HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(Theme.tertiary)
            Image(systemName: tab.symbol)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 15)
            Text(tab.title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 4)
            if config.hotkeyTabModifiers != 0, let number = vm.hotkeyNumber(of: tab) {
                Text(verbatim: Shortcut.symbols(config.hotkeyTabModifiers) + number)
                    .font(.system(size: 9, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Theme.tertiary)
                    .padding(.horizontal, 4)
                    .frame(height: 15)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.06)))
            }
            if tab.canHide {
                Toggle("", isOn: Binding(
                    get: { vm.isVisible(tab) },
                    set: { vm.setVisible(tab, $0) }
                ))
                .toggleStyle(NotchToggleStyle())
                .labelsHidden()
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 26)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.white.opacity(0.001))
        )
        .contentShape(Rectangle())
        .opacity(visible ? 1 : 0.5)
        .overlay(alignment: .top) { if target == tab.rawValue { gap } }
        .draggable(tab.rawValue) {
            Label(tab.title, systemImage: tab.symbol)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.black.opacity(0.8)))
                .foregroundStyle(.white)
        }
        .dropDestination(for: String.self) { items, _ in
            drop(items, right: right, before: tab)
        } isTargeted: { hovering in
            hover(tab.rawValue, hovering)
        }
    }

    /// Where the dragged tab will land: a line above the row it goes before.
    private var gap: some View {
        Capsule()
            .fill(Color.accentColor)
            .frame(height: 2)
            .padding(.horizontal, 4)
            .offset(y: -1.5)
            .allowsHitTesting(false)
    }

    private func hover(_ id: String, _ hovering: Bool) {
        if hovering {
            target = id
        } else if target == id {
            target = nil
        }
    }

    private func drop(_ items: [String], right: Bool, before anchor: Tab?) -> Bool {
        target = nil
        guard let raw = items.first, let tab = Tab(rawValue: raw) else { return false }
        withAnimation(Theme.contentAnimation) {
            vm.moveTab(tab, toRight: right, before: anchor)
        }
        return true
    }
}

/// A button that shows a shortcut and, clicked, records the next one.
/// Esc cancels, ⌫ clears. A shortcut needs ⌘, ⌥ or ⌃ — anything else would
/// take a key away from typing everywhere — except an F-key, which is free.
struct ShortcutRecorder: View {
    let shortcut: Shortcut?
    let onChange: (Shortcut?) -> Void
    /// The panel has to hold the keyboard for the keystroke to reach it.
    @Binding var wantsKeyboard: Bool

    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            recording ? stop() : start()
        } label: {
            Text(recording ? localized("Press keys…") : (shortcut?.display ?? localized("None")))
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(recording ? Color.white : (shortcut == nil ? Theme.tertiary : Theme.secondary))
                .padding(.horizontal, 10)
                .frame(minWidth: 70)
                .frame(height: 20)
                .background(
                    Capsule().fill(recording ? Color.accentColor.opacity(0.85) : Theme.surfaceHover)
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        HotKeys.shared.suspend()
        wantsKeyboard = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handle(event)
            return nil
        }
    }

    private func stop() {
        guard recording else { return }
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        HotKeys.shared.resume()
        wantsKeyboard = false
    }

    private func handle(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let code = event.keyCode
        if flags.isEmpty, code == UInt16(kVK_Escape) {
            stop()
            return
        }
        if flags.isEmpty, code == UInt16(kVK_Delete) || code == UInt16(kVK_ForwardDelete) {
            onChange(nil)
            stop()
            return
        }
        guard !flags.intersection([.command, .option, .control]).isEmpty || Shortcut.isFunctionKey(code) else {
            NSSound.beep()
            return
        }
        onChange(Shortcut(keyCode: code, modifiers: flags.rawValue))
        stop()
    }
}
