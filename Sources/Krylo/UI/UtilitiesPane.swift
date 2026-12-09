import SwiftUI

/// The keyboard lock as a tile on the left, the small screen tools stacked on
/// the right. A QR code, when asked for, takes the whole pane: it is there to
/// be scanned, and a small one is not.
struct UtilitiesPane: View {
    @ObservedObject var lock: KeyboardLock
    @ObservedObject var tools: ScreenTools

    /// Read from the lock rather than kept here: one of the reasons — secure
    /// input coming up mid-wipe — is raised by a timer with no press behind it,
    /// and a copy in the view would never hear about it.
    ///
    /// An interruption wins: it describes a lock that was running a moment ago,
    /// which is newer news than why an earlier press did not start one.
    private var reason: KeyboardLock.Refusal? { lock.interruption ?? lock.refusal }
    private var wasInterrupted: Bool { lock.interruption != nil }

    var body: some View {
        ZStack {
            HStack(spacing: 10) {
                lockTile
                    .frame(width: 196)
                VStack(spacing: 6) {
                    toolRow(
                        .text,
                        symbol: "text.viewfinder",
                        title: localized("Text from Screen"),
                        note: textNote
                    ) { tools.captureText() }
                    toolRow(
                        .color,
                        symbol: "eyedropper",
                        title: localized("Color Picker"),
                        note: colorNote,
                        swatch: tools.colorResult?.color
                    ) { tools.pickColor() }
                    toolRow(
                        .qr,
                        symbol: "qrcode",
                        title: localized("QR from Clipboard"),
                        note: qrNote
                    ) { tools.showQR() }
                }
            }
            if let qr = tools.qr {
                qrSheet(image: qr.image, text: qr.text, isLink: qr.isLink)
                    .transition(.opacity)
            }
        }
        .animation(Theme.contentAnimation, value: tools.qr?.text)
        // A code from the last visit is not what anyone comes back for.
        .onDisappear { tools.closeQR() }
    }

    // MARK: - Tools

    private func problem(for tool: ScreenTools.Tool) -> String? {
        guard let problem = tools.problem, problem.tool == tool else { return nil }
        return problem.message
    }

    private var textNote: (String, Bool) {
        if let message = problem(for: .text) { return (message, true) }
        if let text = tools.textResult {
            let line = text.replacingOccurrences(of: "\n", with: " ")
            return (localized("Copied: %@", String(line.prefix(60))), false)
        }
        return (localized("Select an area — its text goes to the clipboard"), false)
    }

    private var colorNote: (String, Bool) {
        if let hex = tools.colorResult?.hex { return (localized("Copied: %@", hex), false) }
        return (localized("Click any pixel — its HEX goes to the clipboard"), false)
    }

    private var qrNote: (String, Bool) {
        if let message = problem(for: .qr) { return (message, true) }
        return (localized("Turns the copied link into a code for your phone"), false)
    }

    private func toolRow(
        _ tool: ScreenTools.Tool,
        symbol: String,
        title: String,
        note: (text: String, isProblem: Bool),
        swatch: NSColor? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(.white)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white)
                    Text(verbatim: note.text)
                        .font(.system(size: 10))
                        .foregroundStyle(note.isProblem ? Color.orange.opacity(0.9) : Theme.tertiary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 4)
                if tools.busy == tool {
                    ProgressView()
                        .controlSize(.small)
                } else if let swatch {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color(nsColor: swatch))
                        .frame(width: 18, height: 18)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(Theme.hairline, lineWidth: 1)
                        )
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.surface)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(tools.busy != nil)
    }

    private func qrSheet(image: NSImage, text: String, isLink: Bool) -> some View {
        HStack(spacing: 16) {
            Image(nsImage: image)
                .interpolation(.none)
                .resizable()
                .frame(width: 132, height: 132)
                .padding(7)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white)
                )
            VStack(alignment: .leading, spacing: 8) {
                Text(localized("Point your phone's camera at the code"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                Text(isLink
                     ? localized("The phone opens the link")
                     : localized("The phone opens a page with a Copy button"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                Text(verbatim: text)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                Button {
                    tools.closeQR()
                } label: {
                    Text(localized("Close"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 24)
                        .background(Capsule().fill(Theme.surfaceHover))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.94))
        )
    }

    // MARK: - Keyboard lock

    private var lockTile: some View {
        Button {
            press()
        } label: {
            VStack(spacing: 8) {
                Image(systemName: reason == nil ? "keyboard" : "hand.raised.fill")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(reason == nil ? .white : Color.white.opacity(0.75))

                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)

                Text(caption)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.hairline, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .animation(Theme.contentAnimation, value: reason)
        // Drops the press-time reason only: the permission may well have been
        // granted in between, and the pane should not still be asking. What the
        // pane came here to show — why a running lock ended — survives, because
        // the panel is folded at the moment that is written and this return is
        // the first chance to read it.
        .onAppear { lock.clearRefusal() }
    }

    private var title: String {
        if wasInterrupted { return localized("Lock ended early") }
        switch lock.refusal {
        case nil: return localized("Lock Keyboard")
        case .noAccess: return localized("Allow in Settings")
        case .secureInput: return localized("Input is protected")
        case .tapFailed: return localized("Could not take over input")
        case .busy: return localized("Still unlocking")
        }
    }

    private var caption: String {
        // A lock that ended is a different message from one that never started:
        // nothing is being asked of the user, something is being reported.
        if wasInterrupted {
            return localized("An app turned on secure keyboard entry, so keys stopped\nreaching the lock. It ended instead of pretending")
        }
        switch lock.refusal {
        case nil:
            return localized(
                "Wipe the keys and the screen. Hold Esc or − for %d s to\nunlock; it also unlocks by itself after a minute",
                Int(KeyboardLock.holdToRelease)
            )
        case .noAccess:
            return localized("Cyclop needs Accessibility to swallow keys and clicks.\nSystem Settings → Privacy & Security → Accessibility")
        case .secureInput:
            return localized("An app is holding secure keyboard entry — a password field,\na password manager, a terminal. Close it and press again")
        case .tapFailed:
            return localized("The system refused the event tap. Re-granting Accessibility\nusually fixes it — the permission is tied to the app's signature")
        case .busy:
            return localized("The previous lock is still being taken down.\nPress again in a moment")
        }
    }

    private func press() {
        // A second press on an explained refusal is the way to Settings: for a
        // missing permission because that is where it is granted, and for a
        // failed tap because a rebuilt app is a new signature to TCC and the
        // stale entry has to be replaced by hand. The other two reasons pass
        // through to another attempt — that is what they are waiting for.
        if let reason, reason == .noAccess || reason == .tapFailed {
            lock.openSettings()
            return
        }

        // The system dialog comes with the explanation, not before it.
        if lock.lock() == .noAccess { lock.requestAccess() }
    }
}
