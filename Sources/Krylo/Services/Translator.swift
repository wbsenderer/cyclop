import AppKit
import Translation

/// Apple's on-device translator, driven from the panel.
///
/// The session is not ours to create: `translationTask` hands one over and owns
/// its lifetime, so everything here is about deciding *what* to translate and
/// holding the result. `TranslatePane` supplies the session.
@MainActor
final class Translator: ObservableObject {
    static let russian = Locale.Language(identifier: "ru")
    static let ukrainian = Locale.Language(identifier: "uk")
    static let english = Locale.Language(identifier: "en")
    static let all = [english, russian, ukrainian]

    /// Both ends are always named. Leaving the source to the framework looks
    /// tempting, but its identifier is a separate asset that is not installed
    /// either — auto-detection fails with `unableToIdentifyLanguage`, and the
    /// translation that follows hangs instead of returning an error.
    struct Route: Equatable {
        var source: Locale.Language
        var target: Locale.Language
    }

    /// Keyed by the pane's debounced task. The counter is what makes a retry of
    /// unchanged text a new request rather than a no-op.
    struct Request: Equatable {
        var text: String
        var attempt: Int
    }

    @Published var input = ""
    @Published private(set) var output = ""
    @Published private(set) var failure: String?
    /// The failure is a missing language pack, which is a thing the user can
    /// go and fix — so the pane offers the button that takes them there.
    @Published private(set) var needsDownload = false

    /// Where Latin text goes, and where Cyrillic text goes. Remembered apart:
    /// English in usually wants the home language out, Russian or Ukrainian
    /// in usually wants English — or, now and then, the other one of the two.
    @Published private(set) var latinTarget: String
    @Published private(set) var cyrillicTarget: String

    private static let latinKey = "translate.latinTarget"
    private static let cyrillicKey = "translate.cyrillicTarget"

    private var attempt = 0

    init() {
        let defaults = UserDefaults.standard
        latinTarget = defaults.string(forKey: Self.latinKey) ?? Self.homeLanguage.languageCode?.identifier ?? "ru"
        cyrillicTarget = defaults.string(forKey: Self.cyrillicKey) ?? "en"
    }

    var request: Request { Request(text: input, attempt: attempt) }
    var trimmed: String { input.trimmingCharacters(in: .whitespacesAndNewlines) }
    var route: Route { route(for: trimmed) }

    /// The Cyrillic language assumed when the text gives no clue — the one
    /// the interface is in, Russian unless that is Ukrainian.
    static var homeLanguage: Locale.Language {
        appLanguage.hasPrefix("uk") ? ukrainian : russian
    }

    /// The source by script and letters, the target as last chosen for that
    /// script — never the source itself.
    ///
    /// Decided by letters rather than by language detection: a single word is
    /// far too short to identify reliably, and "привет" comes back as Bulgarian
    /// often enough to matter. і ї є ґ are only Ukrainian, ы э ъ ё only
    /// Russian; a word with neither ("молоко") is taken as the home language.
    func route(for text: String) -> Route {
        let source = Self.detect(text)
        let preferred = Locale.Language(identifier: source == Self.english ? latinTarget : cyrillicTarget)
        if preferred.languageCode != source.languageCode {
            return Route(source: source, target: preferred)
        }
        return Route(source: source, target: source == Self.english ? Self.homeLanguage : Self.english)
    }

    static func detect(_ text: String) -> Locale.Language {
        var ukrainianLetters = 0
        var russianLetters = 0
        var cyrillic = false
        for scalar in text.lowercased().unicodeScalars {
            switch scalar {
            case "\u{0456}", "\u{0457}", "\u{0454}", "\u{0491}":
                ukrainianLetters += 1
                cyrillic = true
            case "\u{044B}", "\u{044D}", "\u{044A}", "\u{0451}":
                russianLetters += 1
                cyrillic = true
            default:
                if (0x0400...0x04FF).contains(scalar.value) { cyrillic = true }
            }
        }
        guard cyrillic else { return english }
        if ukrainianLetters != russianLetters {
            return ukrainianLetters > russianLetters ? ukrainian : russian
        }
        return homeLanguage
    }

    /// The next target for the current text's script: the header of the
    /// result column is the switch.
    func cycleTarget() {
        let current = route
        let options = Self.all.filter { $0.languageCode != current.source.languageCode }
        guard let index = options.firstIndex(where: { $0.languageCode == current.target.languageCode }) else { return }
        let next = options[(index + 1) % options.count].languageCode?.identifier ?? "en"
        if current.source == Self.english {
            latinTarget = next
            UserDefaults.standard.set(next, forKey: Self.latinKey)
        } else {
            cyrillicTarget = next
            UserDefaults.standard.set(next, forKey: Self.cyrillicKey)
        }
        // Same text, new pair: a new request so the pane translates again.
        retry()
    }

    func retry() {
        attempt += 1
    }

    func clear() {
        output = ""
        failure = nil
        needsDownload = false
    }

    func reset() {
        input = ""
        clear()
    }

    func run(_ session: sending TranslationSession) async {
        let text = trimmed
        guard !text.isEmpty else { clear(); return }
        guard let source = session.sourceLanguage, let target = session.targetLanguage else { return }

        // No language pack ships installed. `prepareTranslation()` is what asks
        // for one, but it blocks until its system prompt is answered — and that
        // prompt has nowhere to appear over a borderless panel of an app that
        // never activates, so it would hang forever. Check instead, and send
        // the user to the one place that can actually install it.
        let status = await LanguageAvailability().status(from: source, to: target)
        guard status == .installed else {
            output = ""
            needsDownload = status == .supported
            failure = needsDownload
                ? localized("The %@ → %@ language pack is not installed.", Self.name(source), Self.name(target))
                : localized("macOS does not translate this pair of languages.")
            return
        }

        do {
            let response = try await session.translate(text)
            guard !Task.isCancelled else { return }
            output = response.targetText
            failure = nil
            needsDownload = false
        } catch {
            guard !Task.isCancelled else { return }
            output = ""
            needsDownload = false
            failure = error.localizedDescription
        }
    }

    func copyOutput() {
        guard !output.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(output, forType: .string)
    }

    /// "Русский", "English" — for the column headers. Named in the language the
    /// panel itself is in, not in the system's: those two can differ, and a
    /// column headed in one language above a button worded in another reads as
    /// a mistake.
    static func name(_ language: Locale.Language) -> String {
        guard let code = language.languageCode?.identifier,
              let name = Locale(identifier: appLanguage).localizedString(forLanguageCode: code) else {
            return language.languageCode?.identifier.uppercased() ?? "?"
        }
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// Short code for the header badge — "EN → RU" reads at a glance where a
    /// spelled-out name would not fit in the strip.
    static func code(_ language: Locale.Language) -> String {
        language.languageCode?.identifier.uppercased() ?? "?"
    }

    /// System Settings → General → Language & Region, which is where the
    /// "Translation Languages…" button lives.
    static func openLanguageSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }
}
