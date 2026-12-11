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
    @ObservedObject var config = ConfigStore.shared

    @State var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State var menuBarIconVisible = AppDelegate.isMenuBarIconVisible
    @State var saveClipboardImages = NotchViewModel.saveClipboardImagesEnabled
    @State var displayMode = NotchGeometry.displayMode
    @State var fullSizeNotch = NotchGeometry.drawsFullSizeNotch
    @State var openDelay = ConfigStore.shared.openDelay
    @State var language = InterfaceLanguage.chosen
    @State var watchScreenshotFolder = false
    @State var screenshotUsage: (files: Int, bytes: Int64) = (0, 0)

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
                    displayModeRow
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
                // Which build this is, to compare with another Mac's copy.
                Text(verbatim: "Krylo \(Bundle.main.versionDescription)")
                    .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.tertiary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .center)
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
            displayMode = NotchGeometry.displayMode
            fullSizeNotch = NotchGeometry.drawsFullSizeNotch
            // `config.json` is meant to be edited by hand too.
            openDelay = ConfigStore.shared.openDelay
            watchScreenshotFolder = screenshots.isEnabled
            refreshUsage()
        }
    }

    var clearTitle: String {
        guard screenshotUsage.files > 0 else { return localized("Clear Screenshots Folder") }
        let size = ByteCountFormatter.string(fromByteCount: screenshotUsage.bytes, countStyle: .file)
        return localized("Clear Screenshots Folder (%@)", size)
    }

    var launchAtLoginBinding: Binding<Bool> {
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

    var menuBarIconVisibleBinding: Binding<Bool> {
        Binding(
            get: { menuBarIconVisible },
            set: { wants in
                menuBarIconVisible = wants
                AppDelegate.isMenuBarIconVisible = wants
            }
        )
    }

    var saveClipboardImagesBinding: Binding<Bool> {
        Binding(
            get: { saveClipboardImages },
            set: { wants in
                saveClipboardImages = wants
                NotchViewModel.saveClipboardImagesEnabled = wants
            }
        )
    }

    /// Which screens get the notch. The panels are rebuilt on the spot, so
    /// the choice is its own confirmation.
    var displayModeRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "display.2")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 16)
            Text(localized("Show On"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            HStack(spacing: 3) {
                ForEach(NotchGeometry.DisplayMode.allCases, id: \.self) { mode in
                    let selected = mode == displayMode
                    Button {
                        displayMode = mode
                        NotchGeometry.displayMode = mode
                    } label: {
                        Text(mode.title)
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

    /// Where a display has no cutout, the notch is drawn as a thin strip along
    /// the top edge; this brings back the old one, the height of the menu bar.
    /// Panels rebuild on the spot, so the switch is its own confirmation.
    var fullSizeNotchBinding: Binding<Bool> {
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
    var openDelayBinding: Binding<Double> {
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
    var watchScreenshotFolderBinding: Binding<Bool> {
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
    func refreshUsage() {
        DispatchQueue.global(qos: .userInitiated).async {
            let usage = ScreenshotVault.usage()
            DispatchQueue.main.async { screenshotUsage = usage }
        }
    }
}
