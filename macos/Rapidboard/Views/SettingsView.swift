import AppKit
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
            ShortcutSettingsView()
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }
        }
        .frame(width: 620, height: 560)
    }
}

struct GeneralSettingsView: View {
    @AppStorage(SettingsKeys.snapToGuides) private var snapToGuides = true
    @AppStorage(SettingsKeys.defaultBackground) private var defaultBackground = BoardBackground.dots.rawValue
    @AppStorage(SettingsKeys.boardAppearance) private var boardAppearance = BoardAppearance.system.rawValue
    @AppStorage(SettingsKeys.showConnectionHandles) private var showHandles = true
    @AppStorage(SettingsKeys.stickyColorIndex) private var stickyColorIndex = 0
    @AppStorage(SettingsKeys.fetchLinkPreviews) private var fetchLinkPreviews = true

    var body: some View {
        Form {
            Picker("Board appearance", selection: $boardAppearance) {
                ForEach(BoardAppearance.allCases) { option in
                    Text(option.title).tag(option.rawValue)
                }
            }
            LabeledContent("Version", value: AppVersion.label)
            Toggle("Show connection dots around items", isOn: $showHandles)
            Toggle("Snap items to alignment guides", isOn: $snapToGuides)
            VStack(alignment: .leading, spacing: 2) {
                Toggle("Fetch link previews", isOn: $fetchLinkPreviews)
                Text("Loads the linked web page to show its title and picture on link cards.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Picker("Background for new boards", selection: $defaultBackground) {
                ForEach(BoardBackground.allCases) { background in
                    Text(background.title).tag(background.rawValue)
                }
            }
            Picker("New sticky note color", selection: $stickyColorIndex) {
                ForEach(Array(Palette.stickyColors.enumerated()), id: \.offset) { pair in
                    HStack {
                        Image(nsImage: ColorNames.swatchImage(pair.element))
                        Text(["Yellow", "Orange", "Pink", "Purple", "Blue", "Green", "Gray"][pair.offset])
                    }
                    .tag(pair.offset)
                }
            }
            Section {
                LabeledContent("Boards are stored in") {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([BoardLibrary.shared.rootURL])
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}

struct ShortcutSettingsView: View {
    @EnvironmentObject var shortcuts: ShortcutStore
    @AppStorage(SettingsKeys.singleKeyShortcuts) private var singleKeyShortcuts = true

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Toggle("Single-key shortcuts", isOn: $singleKeyShortcuts)
                Text("Plain keys like S for sticky note or R for rectangle. Turn off so typing never adds items. Shortcuts with ⌘ or ⌃, / for Quick Insert and ? for this list still work. View > Single-Key Shortcuts switches this too.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            Divider()
            List {
                ForEach(ShortcutCategory.allCases) { category in
                    Section(category.rawValue) {
                        ForEach(ShortcutAction.actions(in: category)) { action in
                            HStack {
                                Text(action.title)
                                if action.scope == .canvas {
                                    Text("on the board")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                KeyRecorderButton(action: action)
                                Button {
                                    shortcuts.reset(action)
                                } label: {
                                    Image(systemName: "arrow.uturn.backward")
                                }
                                .buttonStyle(.borderless)
                                .help("Restore the default shortcut")
                                .opacity(shortcuts.isCustomized(action) ? 1 : 0)
                                .disabled(!shortcuts.isCustomized(action))
                            }
                        }
                    }
                }
            }
            Divider()
            HStack(alignment: .top) {
                Text(shortcuts.feedback ?? "Click a shortcut, then press the new keys. Press ⎋ to cancel, or ⌫ to remove the shortcut.")
                    .font(.callout)
                    .foregroundStyle(shortcuts.feedback == nil ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Restore Defaults") { shortcuts.resetAll() }
            }
            .padding(12)
        }
    }
}

/// Shows an action's shortcut and records a new one when clicked.
struct KeyRecorderButton: View {
    let action: ShortcutAction
    @EnvironmentObject var shortcuts: ShortcutStore
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            recording ? stopRecording() : startRecording()
        } label: {
            Text(recording ? "Type shortcut…" : label)
                .monospacedDigit()
                .frame(minWidth: 110)
                .foregroundStyle(recording ? Color.accentColor : (label == "None" ? Color.secondary : Color.primary))
        }
        .onDisappear { stopRecording() }
    }

    private var label: String {
        shortcuts.binding(for: action)?.displayString ?? "None"
    }

    private func startRecording() {
        stopRecording()
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if event.keyCode == KeyCode.escape && flags.isEmpty {
                stopRecording()
                return nil
            }
            if (event.keyCode == KeyCode.delete || event.keyCode == KeyCode.forwardDelete) && flags.isEmpty {
                shortcuts.set(nil, for: action)
                stopRecording()
                return nil
            }
            guard let binding = KeyBinding(event: event) else {
                NSSound.beep()
                return nil
            }
            if let problem = shortcuts.problem(with: binding, for: action) {
                shortcuts.feedback = problem
                NSSound.beep()
                return nil
            }
            shortcuts.set(binding, for: action)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        recording = false
    }
}
