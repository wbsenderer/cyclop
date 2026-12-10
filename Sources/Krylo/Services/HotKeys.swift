import AppKit
import Carbon.HIToolbox

/// A key with modifiers, by physical key: ⌥Space stays ⌥Space whatever the
/// keyboard layout, the same reason `NotchPanel` matches ⌘C by key code.
struct Shortcut: Codable, Equatable, Sendable {
    var keyCode: UInt16
    /// `NSEvent.ModifierFlags` raw value, device-independent part only.
    var modifiers: UInt

    static let none = Shortcut(keyCode: .max, modifiers: 0)
    var isNone: Bool { keyCode == .max }

    static let defaultPanel = Shortcut(keyCode: UInt16(kVK_Space), modifiers: NSEvent.ModifierFlags.option.rawValue)
    static let defaultTabModifiers = NSEvent.ModifierFlags.option.rawValue

    /// 1…9, then 0 — the order the tabs are numbered in.
    static let digitKeys: [UInt16] = [
        kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
        kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_0,
    ].map { UInt16($0) }

    /// The modifier choices offered for the tab digits.
    static let tabModifierChoices: [UInt] = [
        0,
        NSEvent.ModifierFlags.option.rawValue,
        NSEvent.ModifierFlags([.control, .option]).rawValue,
        NSEvent.ModifierFlags([.command, .option]).rawValue,
    ]

    var display: String { Self.symbols(modifiers) + Self.keyName(keyCode) }

    /// "⌃⌥⇧⌘", in the order macOS menus write them.
    static func symbols(_ raw: UInt) -> String {
        let flags = NSEvent.ModifierFlags(rawValue: raw)
        var out = ""
        if flags.contains(.control) { out += "⌃" }
        if flags.contains(.option) { out += "⌥" }
        if flags.contains(.shift) { out += "⇧" }
        if flags.contains(.command) { out += "⌘" }
        return out
    }

    static func carbonModifiers(_ raw: UInt) -> UInt32 {
        let flags = NSEvent.ModifierFlags(rawValue: raw)
        var out: UInt32 = 0
        if flags.contains(.command) { out |= UInt32(cmdKey) }
        if flags.contains(.option) { out |= UInt32(optionKey) }
        if flags.contains(.control) { out |= UInt32(controlKey) }
        if flags.contains(.shift) { out |= UInt32(shiftKey) }
        return out
    }

    /// The key as printed on a US keyboard — the physical key, named once.
    static func keyName(_ code: UInt16) -> String {
        if let name = names[Int(code)] { return name }
        return "#\(code)"
    }

    private static let names: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_Escape: "⎋",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E",
        kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J",
        kVK_ANSI_K: "K", kVK_ANSI_L: "L", kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O",
        kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X", kVK_ANSI_Y: "Y",
        kVK_ANSI_Z: "Z",
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3", kVK_ANSI_4: "4",
        kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]",
        kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".",
        kVK_ANSI_Slash: "/", kVK_ANSI_Backslash: "\\", kVK_ANSI_Grave: "`",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    static func isFunctionKey(_ code: UInt16) -> Bool {
        [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12]
            .contains(Int(code))
    }
}

/// System-wide shortcuts through Carbon's `RegisterEventHotKey` — the one way
/// that needs no Accessibility permission: the system hands over exactly the
/// combinations registered and nothing else, so no keystroke is ever seen
/// that was not meant for the app.
@MainActor
final class HotKeys {
    static let shared = HotKeys()

    /// 0 for the panel shortcut, 1…10 for the tab digits.
    var onPress: ((Int) -> Void)?

    nonisolated static let signature: OSType = 0x4B52_594C // "KRYL"

    private var refs: [EventHotKeyRef] = []
    private var handlerInstalled = false
    private var suspended = false
    /// What is registered now, so the many unrelated settings changes do
    /// not re-register anything.
    private var applied: String?

    /// Registers what Settings asks for. Safe to call on every config change.
    func apply() {
        let config = ConfigStore.shared
        let key = suspended ? "suspended" : "\(config.hotkeyPanel?.display ?? "-")|\(config.hotkeyTabModifiers)"
        guard key != applied else { return }
        applied = key
        unregisterAll()
        guard !suspended else { return }
        installHandler()
        if let panel = config.hotkeyPanel {
            register(panel.keyCode, panel.modifiers, id: 0)
        }
        let tabModifiers = config.hotkeyTabModifiers
        if tabModifiers != 0 {
            for (index, code) in Shortcut.digitKeys.enumerated() {
                register(code, tabModifiers, id: UInt32(index + 1))
            }
        }
    }

    /// While a shortcut is being recorded: a registered combination would be
    /// swallowed by the system before the recorder could see it.
    func suspend() {
        suspended = true
        apply()
    }

    func resume() {
        suspended = false
        apply()
    }

    private func register(_ keyCode: UInt16, _ modifiers: UInt, id: UInt32) {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(keyCode),
            Shortcut.carbonModifiers(modifiers),
            EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            refs.append(ref)
        } else {
            // Usually another app already owns the combination.
            NSLog("Krylo: cannot register shortcut \(Shortcut(keyCode: keyCode, modifiers: modifiers).display) (\(status))")
        }
    }

    private func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
    }

    private func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), hotKeyPressed, 1, &spec, nil, nil)
    }
}

/// Carbon calls this on the main thread; the press is passed on a pass later,
/// out of the Carbon callback.
private func hotKeyPressed(
    _ next: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event else { return OSStatus(eventNotHandledErr) }
    var id = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &id
    )
    guard status == noErr, id.signature == HotKeys.signature else { return OSStatus(eventNotHandledErr) }
    let number = Int(id.id)
    DispatchQueue.main.async {
        MainActor.assumeIsolated { HotKeys.shared.onPress?(number) }
    }
    return noErr
}
