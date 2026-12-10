import SwiftUI
import ServiceManagement

/// What used to live in the status bar menu, minus the two items that belong
/// there: opening the panel and hiding its contents are both things people
/// reach for in a hurry, often without wanting to open the panel at all — the
/// rest is configuration, read rarely, and reads better as a tab like any
/// other than as a menu that grows a new row per feature.
struct SettingsPane: View {
    @ObservedObject var vm: NotchViewModel
    @ObservedObject var shelf: ShelfStore
    let screenshots: ScreenshotFolderWatcher
    /// Held only while a shortcut is being recorded.
    @Binding var wantsKeyboard: Bool
    @ObservedObject private var config = ConfigStore.shared

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var menuBarIconVisible = AppDelegate.isMenuBarIconVisible
    @State private var saveClipboardImages = NotchViewModel.saveClipboardImagesEnabled
    @State private var allDisplays = NotchGeometry.showsOnAllDisplays
    @State private var fullSizeNotch = NotchGeometry.drawsFullSizeNotch
    @State private var openDelay = ConfigStore.shared.openDelay
    @State private var language = InterfaceLanguage.chosen
    @State private var watchScreenshotFolder = false
    @State private var screenshotUsage: (files: Int, bytes: Int64) = (0, 0)

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                section(localized("General")) {
                    toggleRow(
                        symbol: "arrow.forward.to.line",
                        title: localized("Launch at Login"),
                        isOn: launchAtLoginBinding
                    )
                    // Off means the same thing a ⌘-drag off the bar does —
                    // both go through `AppDelegate.isMenuBarIconVisible`, so
                    // whichever one somebody used, this switch shows it (#5).
                    toggleRow(
                        symbol: "eye.fill",
                        title: localized("Show Menu Bar Icon"),
                        isOn: menuBarIconVisibleBinding
                    )
                    openDelayRow
                    languageRow
                    if language != InterfaceLanguage.launched {
                        restartRow
                    }
                }

                section(localized("Background")) {
                    backgroundRow
                    toggleRow(
                        symbol: "waveform",
                        title: localized("Music and Timer in Folded Notch"),
                        isOn: Binding(
                            get: { config.liveActivity },
                            set: { config.liveActivity = $0 }
                        )
                    )
                    companionRow
                    clockRow
                    glowRow
                    glowSlider(
                        symbol: "metronome",
                        title: localized("Glow Speed"),
                        value: Binding(get: { config.glowSpeed }, set: { config.glowSpeed = $0 }),
                        range: ConfigStore.glowSpeedRange,
                        step: 5,
                        label: localized("%d BPM", Int(config.glowSpeed.rounded()))
                    )
                    glowSlider(
                        symbol: "sun.max",
                        title: localized("Glow Strength"),
                        value: Binding(get: { config.glowIntensity }, set: { config.glowIntensity = $0 }),
                        range: ConfigStore.glowIntensityRange,
                        step: 0.1,
                        label: "\(Int((config.glowIntensity * 100).rounded())) %"
                    )
                }

                section(localized("Menu Bar Icon")) {
                    menuBarIconRow
                }

                // The rail is for what gets a glance between other things.
                // A tab used once a month is not banned from it, but it lives
                // there only as long as whoever never uses it can take it off —
                // and off means quiet too: its background stops with the icon.
                VStack(alignment: .leading, spacing: 3) {
                    Text(localized("Show in Panel").uppercased())
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(Theme.tertiary)
                        .padding(.leading, 8)
                    RailOrderEditor(vm: vm)
                }

                section(localized("Keyboard Shortcuts")) {
                    shortcutRow
                    tabShortcutRow
                }

                section(localized("Power (Prykarpattyaoblenergo)")) {
                    powerQueueRow
                    toggleRow(
                        symbol: "bolt.badge.clock",
                        title: localized("Warn in the Notch"),
                        isOn: Binding(get: { config.powerWarnInNotch }, set: { config.powerWarnInNotch = $0 })
                    )
                    toggleRow(
                        symbol: "bell.badge",
                        title: localized("Notify Before a Cut"),
                        isOn: Binding(get: { config.powerNotify }, set: { config.powerNotify = $0 })
                    )
                    powerWarnRow
                    toggleRow(
                        symbol: "bolt.slash",
                        title: localized("Show While the Power Is Off"),
                        isOn: Binding(get: { config.powerShowWhileOff }, set: { config.powerShowWhileOff = $0 })
                    )
                }

                section(localized("Displays")) {
                    toggleRow(
                        symbol: "display.2",
                        title: localized("Show on All Displays"),
                        isOn: allDisplaysBinding
                    )
                    toggleRow(
                        symbol: "rectangle.topthird.inset.filled",
                        title: localized("Full-Height Notch Without a Cutout"),
                        isOn: fullSizeNotchBinding
                    )
                }

                section(localized("Screenshots")) {
                    toggleRow(
                        symbol: "photo.on.rectangle",
                        title: localized("Save Clipboard Screenshots"),
                        isOn: saveClipboardImagesBinding
                    )
                    toggleRow(
                        symbol: "eye",
                        title: localized("Watch Screenshots Folder"),
                        isOn: watchScreenshotFolderBinding
                    )
                    actionRow(symbol: "folder", title: localized("Show Screenshots Folder")) {
                        ScreenshotVault.reveal()
                    }
                    actionRow(
                        symbol: "trash",
                        title: clearTitle,
                        disabled: screenshotUsage.files == 0
                    ) {
                        ScreenshotVault.clear()
                        shelf.load()
                        // The files were just deleted, so the cards have to go
                        // with them. Safe to look here: the vault lives in the
                        // app's own folder, which macOS does not guard.
                        shelf.refreshFromDisk()
                        refreshUsage()
                    }
                }

                section(localized("Snippets")) {
                    actionRow(symbol: "doc.text", title: localized("Show Snippets File")) {
                        vm.snippets.reveal()
                    }
                }

                // What lives in this file is documented in #67: everything
                // above that makes sense on another Mac, in one place instead
                // of five.
                section(localized("Configuration")) {
                    if config.fileBroken { configBrokenNotice }
                    actionRow(symbol: "gearshape", title: localized("Show Config File")) {
                        ConfigStore.reveal()
                    }
                }

                // The one door left once the menu bar icon is gone (#5): a
                // status item is not required to hide it any more, so quitting
                // must not require one either. Last on purpose — leaving is
                // not something to meet on the way to a switch.
                section(localized("Cyclop")) {
                    actionRow(symbol: "power", title: localized("Quit Cyclop")) {
                        NSApp.terminate(nil)
                    }
                }
            }
            .padding(.top, 2)
            .padding(.trailing, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Live state, not a snapshot taken once at launch: System Settings can
        // flip Launch at Login from outside, and the folder can empty or fill
        // between visits to this tab (#11 taught the same lesson for the menu
        // this replaces).
        .onAppear {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            // Also flipped by a ⌘-drag off the bar, not only by the switch
            // below it — re-read for the same reason as the rest of this block.
            menuBarIconVisible = AppDelegate.isMenuBarIconVisible
            saveClipboardImages = NotchViewModel.saveClipboardImagesEnabled
            allDisplays = NotchGeometry.showsOnAllDisplays
            fullSizeNotch = NotchGeometry.drawsFullSizeNotch
            // `config.json` is meant to be edited by hand too.
            openDelay = ConfigStore.shared.openDelay
            watchScreenshotFolder = screenshots.isEnabled
            refreshUsage()
        }
    }

    private var clearTitle: String {
        guard screenshotUsage.files > 0 else { return localized("Clear Screenshots Folder") }
        let size = ByteCountFormatter.string(fromByteCount: screenshotUsage.bytes, countStyle: .file)
        return localized("Clear Screenshots Folder (%@)", size)
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin },
            set: { wants in
                do {
                    if wants {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                } catch {
                    NSLog("Cyclop: launch-at-login failed: \(error.localizedDescription)")
                }
                launchAtLogin = SMAppService.mainApp.status == .enabled
            }
        )
    }

    private var menuBarIconVisibleBinding: Binding<Bool> {
        Binding(
            get: { menuBarIconVisible },
            set: { wants in
                menuBarIconVisible = wants
                AppDelegate.isMenuBarIconVisible = wants
            }
        )
    }

    private var saveClipboardImagesBinding: Binding<Bool> {
        Binding(
            get: { saveClipboardImages },
            set: { wants in
                saveClipboardImages = wants
                NotchViewModel.saveClipboardImagesEnabled = wants
            }
        )
    }

    /// Turning this off folds the panel back to one screen — the notched one
    /// if this Mac has a notch, the main display otherwise. The panels are
    /// rebuilt on the spot, so the switch is its own confirmation.
    private var allDisplaysBinding: Binding<Bool> {
        Binding(
            get: { allDisplays },
            set: { wants in
                allDisplays = wants
                NotchGeometry.showsOnAllDisplays = wants
            }
        )
    }

    /// Where a display has no cutout, the notch is drawn as a thin strip along
    /// the top edge; this brings back the old one, the height of the menu bar.
    /// Panels rebuild on the spot, so the switch is its own confirmation.
    private var fullSizeNotchBinding: Binding<Bool> {
        Binding(
            get: { fullSizeNotch },
            set: { wants in
                fullSizeNotch = wants
                NotchGeometry.drawsFullSizeNotch = wants
            }
        )
    }

    /// Takes effect on the next hover, on every screen: the pointer watchers
    /// read it each time they decide, so nothing has to be rebuilt.
    private var openDelayBinding: Binding<Double> {
        Binding(
            get: { openDelay },
            set: { seconds in
                openDelay = seconds
                ConfigStore.shared.openDelay = seconds
            }
        )
    }

    /// Turning off is instant. Turning on goes through the Open panel first —
    /// `requestAccess` is itself the consent, so the switch only follows what
    /// actually happened once the panel closes, not the click that opened it.
    private var watchScreenshotFolderBinding: Binding<Bool> {
        Binding(
            get: { watchScreenshotFolder },
            set: { wants in
                if wants {
                    screenshots.requestAccess { granted in watchScreenshotFolder = granted }
                } else {
                    screenshots.disable()
                    watchScreenshotFolder = false
                }
            }
        )
    }

    /// Off the main thread: walking the folder takes as long as the folder is
    /// big, and this is the thread the whole panel lives on (#11).
    private func refreshUsage() {
        DispatchQueue.global(qos: .userInitiated).async {
            let usage = ScreenshotVault.usage()
            DispatchQueue.main.async { screenshotUsage = usage }
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private func section<Rows: View>(_ title: String, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(Theme.tertiary)
                .padding(.leading, 8)
            VStack(spacing: 1) {
                rows()
            }
            .padding(4)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.surface)
            )
        }
    }

    private func toggleRow(symbol: String, title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 16)
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .toggleStyle(NotchToggleStyle())
                .labelsHidden()
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
    }

    /// One swatch per style; the name of the chosen one sits on the left, so
    /// the row reads as a setting and not as a palette.
    private var backgroundRow: some View {
        let current = PanelBackgroundStyle(rawValue: config.panelBackground) ?? .black
        return HStack(spacing: 8) {
            Image(systemName: "paintpalette")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 16)
            Text(current.title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                ForEach(PanelBackgroundStyle.allCases) { style in
                    Button {
                        config.panelBackground = style.rawValue
                    } label: {
                        PanelBackgroundSwatch(style: style, selected: style == current)
                    }
                    .buttonStyle(.plain)
                    .help(style.title)
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
    }

    /// A slider under the glow switch; dimmed while there is no glow to tune.
    private func glowSlider(
        symbol: String,
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        label: String
    ) -> some View {
        let active = config.liveActivity && config.notchGlow != NotchGlow.Style.off.rawValue
        return HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 16)
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            Slider(value: value, in: range, step: step)
                .controlSize(.mini)
                .tint(.white.opacity(0.7))
                .frame(width: 120)
            Text(verbatim: label)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.secondary)
                .frame(width: 70, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .disabled(!active)
        .opacity(active ? 1 : 0.4)
    }

    /// What sits left in the folded notch while music plays.
    private var companionRow: some View {
        let current = NotchCompanion.current
        return HStack(spacing: 8) {
            Image(systemName: "figure.dance")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 16)
            Text(localized("Left of Notch"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            HStack(spacing: 3) {
                ForEach(NotchCompanion.allCases) { option in
                    let selected = option == current
                    Button {
                        config.notchCompanion = option.rawValue
                    } label: {
                        Text(option.title)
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
            .disabled(!config.liveActivity)
            .opacity(config.liveActivity ? 1 : 0.4)
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
    }

    /// Native names, so the way back is readable from any language.
    private var shortcutRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "keyboard")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 16)
            Text(localized("Open Panel"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            ShortcutRecorder(
                shortcut: config.hotkeyPanel,
                onChange: { config.hotkeyPanel = $0 },
                wantsKeyboard: $wantsKeyboard
            )
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
    }

    /// Which modifiers go with the digits; the numbers themselves follow the
    /// order of the rails above.
    private var tabShortcutRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "number")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 16)
            Text(localized("Tabs"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            HStack(spacing: 3) {
                ForEach(Shortcut.tabModifierChoices, id: \.self) { modifiers in
                    let selected = modifiers == config.hotkeyTabModifiers
                    Button {
                        config.hotkeyTabModifiers = modifiers
                    } label: {
                        Text(verbatim: modifiers == 0 ? localized("Off") : Shortcut.symbols(modifiers) + "1…0")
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
    }

    private var languageRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "globe")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 16)
            Text(localized("Language"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            HStack(spacing: 3) {
                ForEach(InterfaceLanguage.allCases) { option in
                    let selected = option == language
                    Button {
                        InterfaceLanguage.choose(option)
                        language = option
                    } label: {
                        Text(verbatim: option.title)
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
    }

    private var restartRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.orange)
                .frame(width: 16)
            Text(localized("The language changes after a restart"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
            Spacer(minLength: 8)
            Button {
                InterfaceLanguage.relaunch()
            } label: {
                Text(localized("Restart"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 20)
                    .background(Capsule().fill(Color.accentColor))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
    }

    private var clockRow: some View {
        toggleRow(
            symbol: "clock",
            title: localized("Date and Time in the Notch"),
            isOn: Binding(get: { config.showClock }, set: { config.showClock = $0 })
        )
        .disabled(!config.liveActivity)
        .opacity(config.liveActivity ? 1 : 0.4)
    }

    /// Light around the widened notch while music plays.
    private var powerQueueRow: some View {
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

    private func stepButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(enabled ? Color.white : Theme.tertiary)
                .frame(width: 22, height: 20)
                .background(Capsule().fill(Theme.surfaceHover))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private var powerWarnRow: some View {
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

    private var glowRow: some View {
        let current = NotchGlow.Style(rawValue: config.notchGlow) ?? .cover
        return HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 16)
            Text(localized("Notch Glow"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            HStack(spacing: 3) {
                ForEach(NotchGlow.Style.allCases) { style in
                    let selected = style == current
                    Button {
                        config.notchGlow = style.rawValue
                    } label: {
                        Text(style.title)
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
            .disabled(!config.liveActivity)
            .opacity(config.liveActivity ? 1 : 0.4)
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
    }

    /// The symbols on offer, then the user's own picture if there is one, then
    /// the button that asks for a new one.
    private var menuBarIconRow: some View {
        // Read through `config` so the row redraws when the choice changes.
        let current = config.menuBarIcon
        let custom = MenuBarIcon.customFile
        return HStack(spacing: 2) {
            ForEach(MenuBarIcon.symbols, id: \.self) { symbol in
                iconChoice(selected: current == symbol) {
                    MenuBarIcon.select(symbol: symbol)
                } label: {
                    if symbol == MenuBarIcon.feather {
                        Image(nsImage: MenuBarIcon.featherImage())
                            .renderingMode(.template)
                    } else {
                        Image(systemName: symbol)
                            .font(.system(size: 12, weight: .medium))
                    }
                }
            }
            Spacer(minLength: 6)
            if let custom, let picture = MenuBarIcon.customImage(at: custom) {
                iconChoice(selected: MenuBarIcon.isCustom) {
                    MenuBarIcon.selectCustom()
                } label: {
                    Image(nsImage: picture)
                        .renderingMode(picture.isTemplate ? .template : .original)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 15, height: 15)
                }
            }
            iconChoice(selected: false) {
                MenuBarIcon.chooseCustom()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
            }
            .help(localized("Custom Image…"))
        }
        .padding(.horizontal, 6)
        .frame(height: 32)
    }

    private func iconChoice<Label: View>(
        selected: Bool,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) -> some View {
        Button(action: action) {
            label()
                .foregroundStyle(selected ? Color.white : Theme.secondary)
                .frame(width: 26, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(selected ? Theme.surfaceHover : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// A slider, like the teleprompter's speed: the right wait is found by
    /// moving it and reaching for the notch, not by picking from a list.
    /// From 50 ms, the old wait, up to well past any overshoot.
    private var openDelayRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "timer")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 16)
            Text(localized("Open Delay"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            Slider(value: openDelayBinding, in: ConfigStore.openDelayRange, step: 0.05)
                .controlSize(.mini)
                .tint(.white.opacity(0.7))
                .frame(width: 96)
            Text(localized("%d ms", Int((openDelay * 1000).rounded())))
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.secondary)
                .frame(width: 44, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
    }

    /// The refusal to write over a broken file (#7) is only honest if it is
    /// said out loud — same reasoning as `SnippetsPane.brokenNotice`.
    private var configBrokenNotice: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Color.yellow.opacity(0.85))
            Text(localized("config.json is broken — click to open; nothing is overwritten"))
                .font(.system(size: 10))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { ConfigStore.reveal() }
        .padding(.horizontal, 8)
        .frame(height: 26)
    }

    private func actionRow(
        symbol: String,
        title: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
    }
}
