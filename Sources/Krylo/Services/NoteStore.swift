import AppKit
import SwiftUI

struct Note: Identifiable, Codable, Equatable {
    let id: UUID
    /// The plain text — for the list, copying, and telling an empty note.
    var text: String
    var edited: Date
    /// The formatted text, as RTF. Missing in notes written before there was
    /// formatting: those open from `text`.
    var rtf: Data?
    /// A `NoteColor` name, or none.
    var color: String?
    /// A `NoteStatus` name, or none.
    var status: String?
    var pinned: Bool?

    var isDone: Bool { status == NoteStatus.done.rawValue }
    var isPinned: Bool { pinned ?? false }

    /// Ticked and total checklist items, if there are any.
    var checklist: (done: Int, total: Int)? {
        var done = 0
        var total = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("☑ ") { done += 1; total += 1 } else if line.hasPrefix("☐ ") { total += 1 }
        }
        return total > 0 ? (done, total) : nil
    }
}

/// A note's colour: a strip beside it in the list.
enum NoteColor: String, CaseIterable {
    case blue, pink, orange, yellow, green, purple, gray

    var value: Color {
        switch self {
        case .blue: Color(red: 0.30, green: 0.55, blue: 1)
        case .pink: Color(red: 1, green: 0.37, blue: 0.54)
        case .orange: Color(red: 1, green: 0.62, blue: 0.26)
        case .yellow: Color(red: 1, green: 0.82, blue: 0.25)
        case .green: Color(red: 0.24, green: 0.81, blue: 0.56)
        case .purple: Color(red: 0.65, green: 0.55, blue: 0.98)
        case .gray: Color(white: 0.45)
        }
    }
}

/// Where a note stands. "Done" ones sink to the bottom of the list, struck.
enum NoteStatus: String, CaseIterable {
    case idea, progress, important, done

    var title: String {
        switch self {
        case .idea: localized("Idea")
        case .progress: localized("In Progress")
        case .important: localized("Important")
        case .done: localized("Done")
        }
    }

    var tint: Color {
        switch self {
        case .idea: Color(red: 0.78, green: 0.66, blue: 1)
        case .progress: Color(red: 1, green: 0.81, blue: 0.35)
        case .important: Color(red: 1, green: 0.54, blue: 0.54)
        case .done: Color(red: 0.24, green: 0.81, blue: 0.56)
        }
    }
}

/// Scratch notes: somewhere to put a thought down for an hour — and, since
/// they grew colours, statuses, checklists and formatting, somewhere to keep
/// a small list of things going. Still no folders and no search. This replaces the unsaved buffer people keep
/// in one: a phone number from a call, half a link, a thought to come back to
/// — written fast, then deleted or carried off through the clipboard.
///
/// Everything here is shaped by that shortness of life: notes are created
/// empty and instantly, deleted in one click, and the blank ones sweep
/// themselves out when the tab is left. The file they live in is an
/// implementation detail — unlike the snippets file, nobody is expected to
/// edit it by hand.
@MainActor
final class NoteStore: ObservableObject {
    @Published private(set) var notes: [Note] = []
    /// Which note the editor shows. Lives here rather than in the pane so the
    /// choice survives the pane being unmounted with the panel.
    @Published var selected: Note.ID?

    private static let file = Support.file("notes.json")

    private let saves = DebouncedWrite()

    init() {
        load()
    }

    // MARK: - Editing

    /// A new empty note, selected and ready to type into. Newest on top, and
    /// the order never changes afterwards: a list that reshuffles itself on
    /// every edit loses the reader's place for tidiness nobody asked for.
    func add() {
        let note = Note(id: UUID(), text: "", edited: Date())
        notes.insert(note, at: 0)
        selected = note.id
        scheduleSave()
    }

    func update(_ id: Note.ID, text: String, rtf: Data?) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].text != text || notes[index].rtf != rtf else { return }
        notes[index].text = text
        notes[index].rtf = rtf
        notes[index].edited = Date()
        scheduleSave()
    }

    func setColor(_ id: Note.ID, _ color: NoteColor?) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].color = color?.rawValue
        scheduleSave()
    }

    func setStatus(_ id: Note.ID, _ status: NoteStatus?) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].status = status?.rawValue
        scheduleSave()
    }

    func togglePin(_ id: Note.ID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].pinned = !notes[index].isPinned
        scheduleSave()
    }

    /// The list as shown: pinned on top, done at the bottom, otherwise the
    /// order they were made in — editing never moves a note.
    var ordered: [Note] {
        notes.filter(\.isPinned) + notes.filter { !$0.isPinned && !$0.isDone } + notes.filter { !$0.isPinned && $0.isDone }
    }

    func remove(_ id: Note.ID) {
        notes.removeAll { $0.id == id }
        if selected == id { selected = notes.first?.id }
        scheduleSave()
    }

    /// Called when the user leaves the tab: notes that never got any text
    /// sweep themselves out. They cost one hover to recreate, and a trail of
    /// blank cards is exactly the clutter a scratchpad exists to avoid.
    func leave() {
        notes.removeAll { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if let selected, !notes.contains(where: { $0.id == selected }) {
            self.selected = notes.first?.id
        }
        flush()
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: Self.file),
              let stored = try? JSONDecoder().decode([Note].self, from: data) else { return }
        notes = stored
        selected = notes.first?.id
    }

    /// A moment after the typing pauses, not on every keystroke: the text
    /// lives in memory either way, and the file only has to be right by the
    /// time somebody could read it.
    private func scheduleSave() {
        saves.schedule { [weak self] in self?.persist() }
    }

    func flush() { saves.flush() }

    private func persist() {
        do {
            try JSONEncoder().encode(notes).write(to: Self.file, options: .atomic)
        } catch {
            NSLog("Cyclop: cannot write notes.json: \(error.localizedDescription)")
        }
    }
}
