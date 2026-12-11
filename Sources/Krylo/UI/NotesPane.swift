import SwiftUI

/// Scratch notes: the list on the left, the note itself on the right.
struct NotesPane: View {
    @ObservedObject var notes: NoteStore
    @ObservedObject var privacy: PrivacyMode
    /// Whether the panel holds the keyboard, so the editor can follow it.
    @Binding var wantsKeyboard: Bool

    /// Bumped to put the caret in the editor (an AppKit view: no FocusState).
    @State private var focusToken = 0
    @StateObject private var editorControl = NoteEditorController()
    /// What the row above the text shows: the tools, or one of the pickers
    /// it opens in place. Pickers live inside the panel rather than in a menu:
    /// a menu reaching past the panel's edge took the pointer outside, and
    /// the panel folded up under it.
    @State private var bar: Bar = .tools

    private enum Bar { case tools, format, status, color }

    /// Per note, like the rows in the other tabs. A curtain over the whole tab
    /// would also cover the only thing here that is not the text — which note
    /// is which — and leave no way to pick one without uncovering it.
    private func hidden(_ id: Note.ID) -> Bool { privacy.hides(.notes, "note.\(id)") }

    private var selectedHidden: Bool {
        guard let id = notes.selected else { return false }
        return hidden(id)
    }

    var body: some View {
        HStack(spacing: 10) {
            list
            editor
        }
        .padding(.top, 2)
        // Arriving means arriving to type. With nothing to select, an empty
        // note is created on the spot: a welcome screen with a button would be
        // slower than the editor window this tab exists to replace.
        .onAppear {
            if notes.notes.isEmpty {
                notes.add()
                // Same deal as the + button below: a note born under the caret
                // is being written by the one person looking at it. Covered,
                // it would arrive with the editor disabled — a focused field
                // that eats no keys, on the tab that exists to be typed into.
                if let id = notes.selected { privacy.reveal("note.\(id)") }
            } else if notes.selected == nil {
                notes.selected = notes.notes.first?.id
            }
        }
        .onChange(of: wantsKeyboard) { _, wants in if wants { focusToken += 1 } }
        .onChange(of: notes.selected) { _, _ in bar = .tools }
    }

    /// What lies over the editor while the chosen note is covered. The editor
    /// itself stays where it is underneath — see the note at the editor.
    private var editorCover: some View {
        ZStack {
            SpoilerField(seed: seed(for: notes.selected))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            if let id = notes.selected {
                Button { privacy.reveal("note.\(id)") } label: {
                    Image(systemName: "eye")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.black.opacity(0.65)))
                }
                .buttonStyle(.plain)
                .pointerStyle(.default)
                .help(localized("Show"))
            }
        }
    }

    private func seed(for id: Note.ID?) -> UInt64 {
        guard let id else { return 0x9E3779B97F4A7C05 }
        return UInt64(bitPattern: Int64(id.hashValue))
    }

    // MARK: - List

    private var list: some View {
        VStack(spacing: 3) {
            Button {
                notes.add()
                // A note created by hand is uncovered from the start: it is
                // being written this second, by the person looking at it, and
                // asking them to uncover their own blank page before typing
                // into it would be a riddle, not a precaution.
                if let id = notes.selected { privacy.reveal("note.\(id)") }
                focusToken += 1
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .semibold))
                    Text("New Note")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(Theme.secondary)
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Theme.surface)
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .pointerStyle(.default)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 3) {
                    ForEach(notes.ordered) { note in
                        NoteRow(
                            note: note,
                            isSelected: notes.selected == note.id,
                            hidden: hidden(note.id),
                            showsEye: privacy.covers(.notes),
                            toggleReveal: { privacy.toggle("note.\(note.id)") },
                            select: {
                                notes.selected = note.id
                                focusToken += 1
                            },
                            delete: {
                                notes.remove(note.id)
                                // The tab's invariant: there is always a note
                                // under the caret.
                                if notes.notes.isEmpty { notes.add() }
                            }
                        )
                    }
                }
                .padding(.bottom, 2)
            }
        }
        .frame(width: 170)
    }

    // MARK: - Editor

    private var current: Note? {
        guard let id = notes.selected else { return nil }
        return notes.notes.first { $0.id == id }
    }

    private var currentText: String { current?.text ?? "" }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 6) {
            toolbar
                .opacity(selectedHidden ? 0.35 : 1)
                .disabled(selectedHidden)
            ZStack(alignment: .topLeading) {
                // One editor for all notes, deliberately NOT remounted per
                // note: a focused view torn down hands SwiftUI's focus cleanup
                // a moment to fire after the next request, and new notes
                // arrived without a caret. The note's text is swapped inside a
                // view that never dies (see `RichNoteEditor.Coordinator.load`).
                RichNoteEditor(
                    noteID: notes.selected,
                    rtf: current?.rtf,
                    plain: currentText,
                    editable: !selectedHidden,
                    focusToken: focusToken,
                    controller: editorControl,
                    onChange: { rtf, text in
                        guard let id = notes.selected else { return }
                        notes.update(id, text: text, rtf: rtf)
                    },
                    // Esc hands the keyboard back, and only that. It never
                    // clears: this pane holds the one kind of text that cannot
                    // be re-derived from anywhere.
                    onEscape: { wantsKeyboard = false }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .onAppear {
                    if wantsKeyboard { focusToken += 1 }
                }

                if currentText.isEmpty {
                    Text("Jot something down…")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.tertiary)
                        .padding(.top, 2)
                        .allowsHitTesting(false)
                }
            }
            // Covered, the editor is faded out and made read-only rather than
            // taken out of the view tree — see the note above.
            .opacity(selectedHidden ? 0 : 1)
            .overlay {
                if selectedHidden { editorCover }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Theme.surface)
        )
    }

    // MARK: - Toolbar

    @ViewBuilder
    private var toolbar: some View {
        HStack(spacing: 4) {
            switch bar {
            case .tools: tools
            case .format: formatBar
            case .status: statusBar
            case .color: colorBar
            }
        }
        .frame(height: 22)
        .animation(Theme.contentAnimation, value: bar)
    }

    private var tools: some View {
        Group {
            tool("textformat", help: localized("Format")) { bar = .format }
            tool("checklist", help: localized("Checklist")) { editorControl.toggleChecklist() }
            tool("list.bullet", help: localized("List")) { editorControl.cycleList() }
            Spacer(minLength: 4)
            if let note = current {
                statusButton(note)
                Button { bar = .color } label: {
                    Circle()
                        .fill(note.color.flatMap(NoteColor.init(rawValue:))?.value ?? Color.clear)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 1.2))
                        .frame(width: 14, height: 14)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(localized("Colour"))
                tool(note.isPinned ? "pin.fill" : "pin", help: note.isPinned ? localized("Unpin") : localized("Pin"),
                     tint: note.isPinned ? Color.orange : nil) {
                    notes.togglePin(note.id)
                }
                if !note.text.isEmpty {
                    CopyNoteButton(text: note.text, rtf: note.rtf)
                }
            }
        }
    }

    private func statusButton(_ note: Note) -> some View {
        let status = note.status.flatMap(NoteStatus.init(rawValue:))
        return Button { bar = .status } label: {
            Text(status?.title ?? localized("Status"))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(status?.tint ?? Theme.secondary)
                .padding(.horizontal, 7)
                .frame(height: 18)
                .background(Capsule().fill((status?.tint ?? Color.white).opacity(0.14)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var formatBar: some View {
        Group {
            ForEach(NoteParagraphStyle.allCases, id: \.self) { style in
                chip(style.title) { editorControl.apply(style) }
            }
            Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1, height: 14)
            tool("bold", help: localized("Bold")) { editorControl.toggle(.bold) }
            tool("italic", help: localized("Italic")) { editorControl.toggle(.italic) }
            tool("underline", help: localized("Underline")) { editorControl.toggle(.underline) }
            tool("strikethrough", help: localized("Strikethrough")) { editorControl.toggle(.strikethrough) }
            Spacer(minLength: 2)
            tool("xmark", help: localized("Close")) { bar = .tools }
        }
    }

    private var statusBar: some View {
        Group {
            if let note = current {
                chip(localized("None"), selected: note.status == nil) {
                    notes.setStatus(note.id, nil)
                    bar = .tools
                }
                ForEach(NoteStatus.allCases, id: \.self) { status in
                    chip(status.title, tint: status.tint, selected: note.status == status.rawValue) {
                        notes.setStatus(note.id, status)
                        bar = .tools
                    }
                }
            }
            Spacer(minLength: 2)
            tool("xmark", help: localized("Close")) { bar = .tools }
        }
    }

    private var colorBar: some View {
        Group {
            if let note = current {
                Button {
                    notes.setColor(note.id, nil)
                    bar = .tools
                } label: {
                    Circle()
                        .strokeBorder(Color.white.opacity(0.45), lineWidth: 1.2)
                        .overlay(Rectangle().fill(Color.white.opacity(0.45)).frame(width: 1.2).rotationEffect(.degrees(45)))
                        .frame(width: 15, height: 15)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(localized("None"))
                ForEach(NoteColor.allCases, id: \.self) { color in
                    Button {
                        notes.setColor(note.id, color)
                        bar = .tools
                    } label: {
                        Circle()
                            .fill(color.value)
                            .overlay(Circle().strokeBorder(Color.white, lineWidth: note.color == color.rawValue ? 2 : 0))
                            .frame(width: 15, height: 15)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 2)
            tool("xmark", help: localized("Close")) { bar = .tools }
        }
    }

    private func tool(_ symbol: String, help: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(tint ?? Theme.secondary)
                .frame(width: 24, height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.0001)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.default)
        .help(help)
    }

    private func chip(_ title: String, tint: Color? = nil, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(tint ?? (selected ? Color.white : Theme.secondary))
                .padding(.horizontal, 7)
                .frame(height: 20)
                .background(Capsule().fill(selected ? Theme.surfaceHover : Color.white.opacity(0.06)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .pointerStyle(.default)
    }
}

private struct NoteRow: View {
    let note: Note
    let isSelected: Bool
    let hidden: Bool
    let showsEye: Bool
    let toggleReveal: () -> Void
    let select: () -> Void
    let delete: () -> Void

    @State private var hovering = false

    /// Shown in place of the first line while the note is covered. A note has
    /// no name of its own — the list borrows its opening words, which is the
    /// text itself — so the time it was last touched stands in: enough to tell
    /// two notes apart and to recognise the one just written, and it says
    /// nothing about what is in them.
    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("Hm")
        return f
    }()

    private var color: Color? { note.color.flatMap(NoteColor.init(rawValue:))?.value }
    private var status: NoteStatus? { note.status.flatMap(NoteStatus.init(rawValue:)) }

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(color ?? Color.clear)
                .frame(width: 3, height: 14)
            if hidden {
                Text(Self.clock.string(from: note.edited))
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(isSelected ? Theme.secondary : Theme.tertiary)
                    // The dust beside it asks for every point of the row and
                    // asks with a higher layout priority, so without this the
                    // time is squeezed to nothing — which is the whole reason
                    // it is there. Verified by looking: the covered rows came
                    // out with a blank margin where the time should have been.
                    .fixedSize()
                SpoilerText(
                    text: preview,
                    hidden: true,
                    height: 11,
                    seed: UInt64(bitPattern: Int64(note.id.hashValue))
                )
            } else {
                Text(preview)
                    .font(.system(size: 11, weight: isSelected ? .medium : .regular))
                    .strikethrough(note.isDone, color: Theme.tertiary)
                    .foregroundStyle(note.isDone ? Theme.tertiary : (isSelected ? .white : Theme.secondary))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 4)
            if !hovering {
                if note.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 8))
                        .foregroundStyle(Color.orange.opacity(0.85))
                }
                if let progress = note.checklist {
                    Text(verbatim: "\(progress.done)/\(progress.total)")
                        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(progress.done == progress.total ? NoteStatus.done.tint : Theme.tertiary)
                } else if let status, status != .done {
                    Circle()
                        .fill(status.tint)
                        .frame(width: 6, height: 6)
                        .help(status.title)
                } else if note.isDone {
                    Image(systemName: "checkmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(NoteStatus.done.tint)
                }
            }
            if hovering, showsEye {
                RevealEye(hidden: hidden, action: toggleReveal)
            }
            if hovering {
                Button(action: delete) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                }
                .buttonStyle(.plain)
                .pointerStyle(.default)
                .help(localized("Delete"))
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? Theme.surfaceHover : hovering ? Theme.surface : .clear)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .onHover { hovering = $0 }
        .animation(Theme.contentAnimation, value: hovering)
    }

    /// The first line stands in for a title — notes here are too short-lived
    /// to deserve naming as a separate step.
    private var preview: String {
        var line = note.text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines).first ?? ""
        // A first line that is a list item reads better without its mark.
        let mark = NoteFormat.prefix(of: line)
        if mark != .none { line = String(line.dropFirst(mark.length)) }
        return line.isEmpty ? localized("Empty note") : line
    }
}

/// Copies the note both ways: formatted for apps that take it, plain for the
/// rest.
private struct CopyNoteButton: View {
    let text: String
    let rtf: Data?

    var body: some View {
        CopyButton {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            if let rtf { pasteboard.setData(rtf, forType: .rtf) }
            pasteboard.setString(text, forType: .string)
        }
    }
}
