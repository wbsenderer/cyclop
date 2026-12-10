import AppKit

/// The language of the interface, picked in Settings instead of following
/// the system.
///
/// It works the way macOS's own per-app language does (System Settings →
/// General → Language & Region → Applications): `AppleLanguages` in the app's
/// own preferences domain. Everything follows it at once — `Text` literals,
/// `localized`, `appLanguage` and the formatters built on it — because the
/// bundle reads it when it starts. Which is also why the switch takes a
/// relaunch: a running app has already chosen its tables, and swapping them
/// under live views would leave half the panel in the old language.
enum InterfaceLanguage: String, CaseIterable, Identifiable {
    case auto
    case ru
    case uk
    case en

    var id: String { rawValue }

    /// Each language in its own words, so it can be found whatever the
    /// interface is in now.
    var title: String {
        switch self {
        case .auto: localized("Auto")
        case .ru: "Русский"
        case .uk: "Українська"
        case .en: "English"
        }
    }

    private static let choiceKey = "interface.language"
    private static let appleLanguagesKey = "AppleLanguages"

    static var chosen: InterfaceLanguage {
        InterfaceLanguage(rawValue: UserDefaults.standard.string(forKey: choiceKey) ?? "") ?? .auto
    }

    /// What this run started with; a different `chosen` means a relaunch is due.
    static let launched = chosen

    static func choose(_ language: InterfaceLanguage) {
        let defaults = UserDefaults.standard
        defaults.set(language.rawValue, forKey: choiceKey)
        if language == .auto {
            // Back to whatever the system and its per-app setting say.
            defaults.removeObject(forKey: appleLanguagesKey)
        } else {
            defaults.set([language.rawValue], forKey: appleLanguagesKey)
        }
    }

    /// Opens a fresh copy once this one has gone. A shell that outlives the
    /// app waits a moment, so `open` does not just bring the quitting one
    /// to the front.
    @MainActor
    static func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        // The path goes in as $0, never into the script text.
        task.arguments = ["-c", "sleep 0.8; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        do {
            try task.run()
        } catch {
            NSLog("Krylo: cannot relaunch: \(error.localizedDescription)")
            return
        }
        NSApp.terminate(nil)
    }
}
