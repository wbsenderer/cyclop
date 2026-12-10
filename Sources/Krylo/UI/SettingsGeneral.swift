import SwiftUI

/// General rows: language, open delay, keyboard shortcuts. Split out of `SettingsPane.swift`;
/// the state they read lives there.
extension SettingsPane {
    var languageRow: some View {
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

    var restartRow: some View {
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

    /// A slider, like the teleprompter's speed: the right wait is found by
    /// moving it and reaching for the notch, not by picking from a list.
    /// From 50 ms, the old wait, up to well past any overshoot.
    var openDelayRow: some View {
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

    /// Native names, so the way back is readable from any language.
    var shortcutRow: some View {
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
    var tabShortcutRow: some View {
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
}
