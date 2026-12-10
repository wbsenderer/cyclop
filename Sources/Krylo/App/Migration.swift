import Foundation

/// The move from the old name, done once, before anything else reads a file
/// or a preference.
///
/// The app used to be Cyclop, with its own bundle identifier and its own
/// folders. Under the new name macOS treats it as a different app: a fresh
/// preferences domain, nothing in `Application Support/Krylo`. Without this,
/// the first launch would look like a first install — notes, snippets, the
/// shelf and every switch gone.
///
/// Folders are moved, not copied: the old app is meant to be deleted, and two
/// copies of the notes would drift apart the first time either is edited.
/// Nothing is overwritten — a folder that already exists under the new name
/// is left as it is, and so is any preference already set.
enum Migration {
    private static let oldBundleID = "com.cyclop.app"
    private static let doneKey = "migration.fromCyclop"
    private static let oldName = "Cyclop"
    private static let newName = "Krylo"

    static func run() {
        sweepNotchGIFs()
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: doneKey) else { return }
        defaults.set(true, forKey: doneKey)

        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let pictures = fm.homeDirectoryForCurrentUser.appendingPathComponent("Pictures", isDirectory: true)
        let oldSupport = support.appendingPathComponent(oldName, isDirectory: true)
        let newSupport = support.appendingPathComponent(newName, isDirectory: true)
        let oldPictures = pictures.appendingPathComponent(oldName, isDirectory: true)
        let newPictures = pictures.appendingPathComponent(newName, isDirectory: true)

        let movedSupport = move(oldSupport, to: newSupport)
        let movedPictures = move(oldPictures, to: newPictures)

        // Preferences: shelf, calendar choices, the screenshot folder, the
        // menu bar icon's visibility. Copied key by key, never over a value
        // the new app already has.
        if let old = defaults.persistentDomain(forName: oldBundleID) {
            for (key, value) in old where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }

        // The shelf remembers files by path, and the screenshots on it lived in
        // the folders just moved.
        if movedSupport || movedPictures, let paths = defaults.stringArray(forKey: "shelf.urls") {
            let rewritten = paths.map { path in
                rebase(rebase(path, from: oldPictures, to: newPictures), from: oldSupport, to: newSupport)
            }
            defaults.set(rewritten, forKey: "shelf.urls")
        }

        // The old default menu bar icon was the eye; whoever never changed it
        // gets the new mark. A deliberate choice is kept.
        if movedSupport {
            switchDefaultIcon(in: newSupport.appendingPathComponent("config.json"))
        }
    }

    /// The GIF companion is gone. Its picture was the app's own copy, made
    /// when it was picked (`notch-<time>.gif` next to `config.json`) — the
    /// original stays wherever the user had it — so the copy goes too.
    private static func sweepNotchGIFs() {
        let fm = FileManager.default
        let folder = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(newName, isDirectory: true)
        guard let names = try? fm.contentsOfDirectory(atPath: folder.path) else { return }
        for name in names where name.hasPrefix("notch-") && name.hasSuffix(".gif") {
            try? fm.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    private static func move(_ source: URL, to target: URL) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path), !fm.fileExists(atPath: target.path) else { return false }
        do {
            try fm.moveItem(at: source, to: target)
            return true
        } catch {
            NSLog("Krylo: could not move \(source.path): \(error.localizedDescription)")
            return false
        }
    }

    private static func rebase(_ path: String, from old: URL, to new: URL) -> String {
        let prefix = old.path + "/"
        guard path.hasPrefix(prefix) else { return path }
        return new.path + "/" + path.dropFirst(prefix.count)
    }

    private static func switchDefaultIcon(in file: URL) {
        guard let data = try? Data(contentsOf: file),
              var json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return }
        let icon = json["menuBarIcon"] as? String ?? "eye.fill"
        guard icon == "eye.fill" else { return }
        json["menuBarIcon"] = "krylo.feather"
        guard let out = try? JSONSerialization.data(
            withJSONObject: json,
            options: [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys]
        ) else { return }
        try? out.write(to: file, options: .atomic)
    }
}
