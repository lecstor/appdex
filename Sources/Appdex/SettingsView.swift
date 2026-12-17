import SwiftUI

@MainActor
final class SettingsModel: ObservableObject {
    @Published var shortcutText = ""
    @Published var shortcutIsDefault = true
    @Published var shortcutRegistered = true
    @Published var isRecording = false
    @Published var shortcutError: String?

    @Published var loginState: LoginItem.State = .disabled
    @Published var loginError: String?

    var onToggleRecording: () -> Void = {}
    var onResetShortcut: () -> Void = {}
    var onSetLoginEnabled: (Bool) -> Void = { _ in }
    var onOpenLoginItems: () -> Void = {}
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section("Keyboard shortcut") {
                LabeledContent("Show Appdex") {
                    HStack(spacing: 8) {
                        Button(action: model.onToggleRecording) {
                            Text(model.isRecording ? "Type shortcut…" : model.shortcutText)
                                .frame(minWidth: 120)
                        }
                        .accessibilityLabel(model.isRecording
                            ? "Recording shortcut. Press the new shortcut, or Escape to cancel."
                            : "Shortcut \(model.shortcutText). Click to change.")
                        Button("Reset", action: model.onResetShortcut)
                            .disabled(model.shortcutIsDefault || model.isRecording)
                    }
                }
                if let error = model.shortcutError {
                    note(error, warning: true)
                } else if !model.shortcutRegistered {
                    note("macOS wouldn't register this shortcut. Another app may be using it, so pick a different one.", warning: true)
                } else if model.isRecording {
                    note("Press the new shortcut. Esc cancels.")
                } else {
                    note("Click the shortcut to change it. It needs ⌥ or ⌃, except F-keys. Shortcuts macOS already uses take priority.")
                }
            }

            Section("Startup") {
                Toggle("Start Appdex at login", isOn: Binding(
                    get: { model.loginState == .enabled || model.loginState == .requiresApproval },
                    set: { model.onSetLoginEnabled($0) }
                ))
                .disabled(model.loginState == .unavailable)

                switch model.loginState {
                case .requiresApproval:
                    HStack {
                        note("Appdex is switched off in System Settings › Login Items.", warning: true)
                        Spacer()
                        Button("Open Login Items", action: model.onOpenLoginItems)
                    }
                case .unavailable:
                    note("Not available when running outside the app bundle.", warning: true)
                default:
                    note("Appdex starts in the background. The launcher opens when you press the shortcut.")
                }
                if let error = model.loginError {
                    note(error, warning: true)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func note(_ text: String, warning: Bool = false) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(warning ? Color.orange : Color.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
