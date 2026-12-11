import AppKit
import SwiftUI

// The notes editor: AppKit's own rich text view, with the parts of Apple
// Notes that fit a panel this size — paragraph styles, bold / italic /
// underline / strikethrough, checklists, bullet and numbered lists, and links
// that open on a click.
//
// Lists and checklists are plain characters at the start of a line ("☐ ",
// "☑ ", "• ", "1. "), not AppKit text lists: they survive RTF, copy out as
// readable plain text, and continue on Return the way Markdown-ish editors do.

// MARK: - Formatting rules

enum NoteParagraphStyle: CaseIterable {
    case title, heading, body, mono

    var font: NSFont {
        switch self {
        case .title: .systemFont(ofSize: 18, weight: .bold)
        case .heading: .systemFont(ofSize: 14.5, weight: .semibold)
        case .body: .systemFont(ofSize: 12.5)
        case .mono: .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        }
    }

    var title: String {
        switch self {
        case .title: localized("Title")
        case .heading: localized("Heading")
        case .body: localized("Body")
        case .mono: localized("Monospaced")
        }
    }
}

@MainActor
enum NoteFormat {
    static let ink = NSColor.white.withAlphaComponent(0.92)
    static let doneInk = NSColor.white.withAlphaComponent(0.4)
    static let checkedBox = NSColor(red: 0.24, green: 0.81, blue: 0.56, alpha: 1)
    static let uncheckedBox = NSColor.white.withAlphaComponent(0.55)

    static var base: [NSAttributedString.Key: Any] {
        [.font: NoteParagraphStyle.body.font, .foregroundColor: ink]
    }

    nonisolated static let unchecked = "☐"
    nonisolated static let checked = "☑"

    /// What a line starts with, and the length of that start.
    enum Prefix: Equatable {
        case none
        case box(checked: Bool)
        case bullet
        case number(Int)

        var length: Int {
            switch self {
            case .none: 0
            case .box, .bullet: 2
            case .number(let n): "\(n). ".count
            }
        }

        /// What the next line gets on Return.
        var next: String? {
            switch self {
            case .none: nil
            case .box: "☐ "
            case .bullet: "• "
            case .number(let n): "\(n + 1). "
            }
        }
    }

    static func prefix(of line: String) -> Prefix {
        if line.hasPrefix("\(unchecked) ") { return .box(checked: false) }
        if line.hasPrefix("\(checked) ") { return .box(checked: true) }
        if line.hasPrefix("• ") { return .bullet }
        let digits = line.prefix { $0.isNumber }
        if !digits.isEmpty, digits.count <= 3,
           line.dropFirst(digits.count).hasPrefix(". "),
           let n = Int(digits) {
            return .number(n)
        }
        return .none
    }

    /// Paragraph ranges touched by the selection, last first, so edits that
    /// change lengths do not shift the ones still to come.
    static func paragraphs(in view: NSTextView) -> [NSRange] {
        let text = view.string as NSString
        let selection = view.selectedRange()
        var ranges: [NSRange] = []
        var location = text.paragraphRange(for: NSRange(location: selection.location, length: 0)).location
        let end = NSMaxRange(selection)
        repeat {
            let range = text.paragraphRange(for: NSRange(location: location, length: 0))
            ranges.append(range)
            location = NSMaxRange(range)
        } while location < end && location < text.length
        return ranges.reversed()
    }

    /// The paragraph without its trailing line break.
    static func line(_ range: NSRange, in text: NSString) -> String {
        var s = text.substring(with: range)
        if s.hasSuffix("\n") { s.removeLast() }
        return s
    }
}

// MARK: - Commands

/// The toolbar's handle on the editor. Holds the text view weakly; set when
/// the editor is built.
@MainActor
final class NoteEditorController: ObservableObject {
    weak var textView: NoteTextView?

    func focus() {
        guard let view = textView else { return }
        view.window?.makeFirstResponder(view)
    }

    func apply(_ style: NoteParagraphStyle) {
        guard let view = textView, let storage = view.textStorage else { return }
        let ranges = NoteFormat.paragraphs(in: view)
        let whole = ranges.reduce(ranges.first ?? NSRange()) { NSUnionRange($0, $1) }
        guard view.shouldChangeText(in: whole, replacementString: nil) else { return }
        storage.beginEditing()
        for range in ranges where range.length > 0 {
            storage.addAttribute(.font, value: style.font, range: range)
        }
        storage.endEditing()
        view.typingAttributes[.font] = style.font
        view.didChangeText()
        focus()
    }

    enum Trait { case bold, italic }

    func toggle(_ trait: Trait) {
        guard let view = textView, let storage = view.textStorage else { return }
        let manager = NSFontManager.shared
        let mask: NSFontTraitMask = trait == .bold ? .boldFontMask : .italicFontMask
        let selection = view.selectedRange()
        if selection.length == 0 {
            let font = (view.typingAttributes[.font] as? NSFont) ?? NoteParagraphStyle.body.font
            let has = manager.traits(of: font).contains(mask)
            view.typingAttributes[.font] = has
                ? manager.convert(font, toNotHaveTrait: mask)
                : manager.convert(font, toHaveTrait: mask)
            focus()
            return
        }
        var allHave = true
        storage.enumerateAttribute(.font, in: selection) { value, _, _ in
            let font = (value as? NSFont) ?? NoteParagraphStyle.body.font
            if !manager.traits(of: font).contains(mask) { allHave = false }
        }
        guard view.shouldChangeText(in: selection, replacementString: nil) else { return }
        storage.beginEditing()
        storage.enumerateAttribute(.font, in: selection) { value, range, _ in
            let font = (value as? NSFont) ?? NoteParagraphStyle.body.font
            let converted = allHave
                ? manager.convert(font, toNotHaveTrait: mask)
                : manager.convert(font, toHaveTrait: mask)
            storage.addAttribute(.font, value: converted, range: range)
        }
        storage.endEditing()
        view.didChangeText()
        focus()
    }

    enum Line { case underline, strikethrough }

    func toggle(_ line: Line) {
        guard let view = textView, let storage = view.textStorage else { return }
        let key: NSAttributedString.Key = line == .underline ? .underlineStyle : .strikethroughStyle
        let selection = view.selectedRange()
        if selection.length == 0 {
            if view.typingAttributes[key] != nil {
                view.typingAttributes.removeValue(forKey: key)
            } else {
                view.typingAttributes[key] = NSUnderlineStyle.single.rawValue
            }
            focus()
            return
        }
        let current = storage.attribute(key, at: selection.location, effectiveRange: nil)
        guard view.shouldChangeText(in: selection, replacementString: nil) else { return }
        storage.beginEditing()
        if current != nil {
            storage.removeAttribute(key, range: selection)
        } else {
            storage.addAttribute(key, value: NSUnderlineStyle.single.rawValue, range: selection)
        }
        storage.endEditing()
        view.didChangeText()
        focus()
    }

    /// Lines become checklist items, or stop being ones.
    func toggleChecklist() {
        rewritePrefixes { prefix, _ in
            if case .box = prefix { return "" }
            return "\(NoteFormat.unchecked) "
        }
    }

    /// No list → bullets → numbers → no list.
    func cycleList() {
        var number = 0
        let ranges = textView.map { NoteFormat.paragraphs(in: $0) } ?? []
        let firstLine = textView.flatMap { view in
            ranges.last.map { NoteFormat.line($0, in: view.string as NSString) }
        } ?? ""
        let first = NoteFormat.prefix(of: firstLine)
        rewritePrefixes { _, _ in
            switch first {
            case .bullet:
                number += 1
                return "\(number). "
            case .number:
                return ""
            default:
                return "• "
            }
        }
    }

    /// Replaces each touched line's list mark with what `make` returns,
    /// asking top line first, so numbers count down the page.
    private func rewritePrefixes(_ make: (NoteFormat.Prefix, Int) -> String) {
        guard let view = textView, let storage = view.textStorage else { return }
        let text = view.string as NSString
        let ranges = NoteFormat.paragraphs(in: view)
        let ordered = Array(ranges.reversed())
        var replacements: [(NSRange, String)] = []
        for (index, range) in ordered.enumerated() {
            let prefix = NoteFormat.prefix(of: NoteFormat.line(range, in: text))
            let new = make(prefix, index)
            replacements.append((NSRange(location: range.location, length: prefix.length), new))
        }
        let whole = ranges.reduce(ranges.first ?? NSRange()) { NSUnionRange($0, $1) }
        guard view.shouldChangeText(in: whole, replacementString: nil) else { return }
        storage.beginEditing()
        for (range, new) in replacements.reversed() {
            var attributes = NoteFormat.base
            if range.location < storage.length,
               let font = storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont {
                attributes[.font] = font
            }
            if new.hasPrefix(NoteFormat.unchecked) {
                attributes[.foregroundColor] = NoteFormat.uncheckedBox
            }
            storage.replaceCharacters(in: range, with: NSAttributedString(string: new, attributes: attributes))
            // A line that stops being a ticked item stops looking done.
            let lineEnd = NSMaxRange(storage.mutableString.paragraphRange(for: NSRange(location: range.location, length: 0)))
            let bodyStart = range.location + (new as NSString).length
            if lineEnd > bodyStart {
                let body = NSRange(location: bodyStart, length: lineEnd - bodyStart)
                storage.removeAttribute(.strikethroughStyle, range: body)
                storage.addAttribute(.foregroundColor, value: NoteFormat.ink, range: body)
            }
        }
        storage.endEditing()
        view.typingAttributes = NoteFormat.base
        view.didChangeText()
        focus()
    }
}

// MARK: - Text view

final class NoteTextView: NSTextView {
    var onEscape: (() -> Void)?
    weak var controller: NoteEditorController?

    /// A click on a checklist box ticks it; anywhere else is ordinary text.
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let index = characterIndexForInsertion(at: point)
        if isEditable, Self.toggleBox(in: self, near: index) { return }
        super.mouseDown(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53, event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty {
            onEscape?()
            return
        }
        super.keyDown(with: event)
    }

    /// ⌘B, ⌘I, ⌘U as everywhere else on the Mac.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags == .command, window?.firstResponder === self else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "b", "и": controller?.toggle(.bold); return true
        case "i", "ш": controller?.toggle(.italic); return true
        case "u", "г": controller?.toggle(.underline); return true
        default: return super.performKeyEquivalent(with: event)
        }
    }

    /// Text pasted from a web page brings its black ink and its fonts; in a
    /// dark panel that is unreadable. What is pasted takes the note's look.
    override func paste(_ sender: Any?) {
        pasteAsPlainText(sender)
    }

    static func toggleBox(in view: NSTextView, near index: Int) -> Bool {
        guard let storage = view.textStorage else { return false }
        let text = view.string as NSString
        guard text.length > 0 else { return false }
        let clamped = min(max(index, 0), text.length - 1)
        let paragraph = text.paragraphRange(for: NSRange(location: clamped, length: 0))
        guard paragraph.length >= 2, index <= paragraph.location + 1 else { return false }
        let mark = text.substring(with: NSRange(location: paragraph.location, length: 1))
        guard mark == NoteFormat.unchecked || mark == NoteFormat.checked else { return false }
        let ticking = mark == NoteFormat.unchecked
        let markRange = NSRange(location: paragraph.location, length: 1)
        guard view.shouldChangeText(in: paragraph, replacementString: nil) else { return false }
        storage.beginEditing()
        var attributes = storage.attributes(at: paragraph.location, effectiveRange: nil)
        attributes[.foregroundColor] = ticking ? NoteFormat.checkedBox : NoteFormat.uncheckedBox
        storage.replaceCharacters(
            in: markRange,
            with: NSAttributedString(string: ticking ? NoteFormat.checked : NoteFormat.unchecked, attributes: attributes)
        )
        var bodyLength = paragraph.length - 2
        if text.substring(with: paragraph).hasSuffix("\n") { bodyLength -= 1 }
        if bodyLength > 0 {
            let body = NSRange(location: paragraph.location + 2, length: bodyLength)
            if ticking {
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: body)
                storage.addAttribute(.foregroundColor, value: NoteFormat.doneInk, range: body)
            } else {
                storage.removeAttribute(.strikethroughStyle, range: body)
                storage.addAttribute(.foregroundColor, value: NoteFormat.ink, range: body)
            }
        }
        storage.endEditing()
        view.didChangeText()
        return true
    }
}

// MARK: - SwiftUI bridge

struct RichNoteEditor: NSViewRepresentable {
    let noteID: UUID?
    let rtf: Data?
    let plain: String
    let editable: Bool
    /// Bumped to ask for the caret.
    let focusToken: Int
    let controller: NoteEditorController
    let onChange: (Data?, String) -> Void
    let onEscape: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        scroll.borderType = .noBorder

        let view = NoteTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        view.isRichText = true
        view.importsGraphics = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: 0, height: 2)
        view.isAutomaticLinkDetectionEnabled = true
        view.enabledTextCheckingTypes = NSTextCheckingResult.CheckingType.link.rawValue
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.insertionPointColor = .white
        view.linkTextAttributes = [
            .foregroundColor: NSColor(red: 0.49, green: 0.72, blue: 1, alpha: 1),
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand,
        ]
        view.typingAttributes = NoteFormat.base
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.lineFragmentPadding = 0
        view.delegate = context.coordinator
        view.controller = controller
        view.onEscape = onEscape
        scroll.documentView = view
        controller.textView = view

        context.coordinator.load(into: view, id: noteID, rtf: rtf, plain: plain)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? NoteTextView else { return }
        view.onEscape = onEscape
        controller.textView = view
        if context.coordinator.noteID != noteID {
            context.coordinator.load(into: view, id: noteID, rtf: rtf, plain: plain)
        }
        view.isEditable = editable
        view.isSelectable = editable
        if context.coordinator.focusToken != focusToken {
            context.coordinator.focusToken = focusToken
            DispatchQueue.main.async {
                if view.isEditable { view.window?.makeFirstResponder(view) }
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RichNoteEditor
        var noteID: UUID?
        var focusToken: Int
        private var loading = false

        init(_ parent: RichNoteEditor) {
            self.parent = parent
            self.focusToken = parent.focusToken
        }

        /// Swaps the note in. The editor itself is never rebuilt per note:
        /// see the long note in `NotesPane` about focus.
        func load(into view: NSTextView, id: UUID?, rtf: Data?, plain: String) {
            loading = true
            defer { loading = false }
            noteID = id
            let content: NSAttributedString
            if let rtf, let stored = NSAttributedString(rtf: rtf, documentAttributes: nil) {
                content = stored
            } else {
                content = NSAttributedString(string: plain, attributes: NoteFormat.base)
            }
            view.textStorage?.setAttributedString(content)
            view.typingAttributes = NoteFormat.base
            view.undoManager?.removeAllActions()
            // Links in notes written before they were detected.
            view.checkTextInDocument(nil)
            view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
        }

        func textDidChange(_ notification: Notification) {
            guard !loading, let view = notification.object as? NSTextView,
                  let storage = view.textStorage else { return }
            let range = NSRange(location: 0, length: storage.length)
            let rtf = storage.rtf(from: range, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
            parent.onChange(rtf, view.string)
        }

        /// Return carries a list on: a new box, bullet or the next number. On
        /// an empty item it ends the list instead, as in Notes.
        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
            let text = textView.string as NSString
            let caret = textView.selectedRange()
            let paragraph = text.paragraphRange(for: NSRange(location: caret.location, length: 0))
            let line = NoteFormat.line(paragraph, in: text)
            let prefix = NoteFormat.prefix(of: line)
            guard let next = prefix.next else { return false }
            if (line as NSString).length <= prefix.length {
                // An empty item: the list ends here.
                let markRange = NSRange(location: paragraph.location, length: prefix.length)
                if textView.shouldChangeText(in: markRange, replacementString: "") {
                    textView.textStorage?.replaceCharacters(in: markRange, with: "")
                    textView.didChangeText()
                }
                textView.typingAttributes = NoteFormat.base
                return true
            }
            var attributes = NoteFormat.base
            if let font = textView.typingAttributes[.font] { attributes[.font] = font }
            let insert = NSMutableAttributedString(string: "\n", attributes: attributes)
            var markAttributes = attributes
            if next.hasPrefix(NoteFormat.unchecked) { markAttributes[.foregroundColor] = NoteFormat.uncheckedBox }
            insert.append(NSAttributedString(string: next, attributes: markAttributes))
            if textView.shouldChangeText(in: caret, replacementString: insert.string) {
                textView.textStorage?.replaceCharacters(in: caret, with: insert)
                textView.setSelectedRange(NSRange(location: caret.location + insert.length, length: 0))
                textView.didChangeText()
            }
            textView.typingAttributes = attributes
            return true
        }
    }
}
