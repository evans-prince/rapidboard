import SwiftUI

/// A cheat sheet of every shortcut, opened with ? on the board or ⌘/.
struct ShortcutSheetView: View {
    @EnvironmentObject var shortcuts: ShortcutStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingsKeys.singleKeyShortcuts) private var singleKeyShortcuts = true

    private let columns = [GridItem(.flexible(), alignment: .top), GridItem(.flexible(), alignment: .top),
                           GridItem(.flexible(), alignment: .top)]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Keyboard Shortcuts")
                    .font(.title2.bold())
                Spacer()
                Toggle("Single-key shortcuts", isOn: $singleKeyShortcuts)
                    .toggleStyle(.switch)
                    .help("When off, plain keys like S or R never add items")
                SettingsLink {
                    Text("Customize…")
                }
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(20)
            Divider()
            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
                    ForEach(ShortcutCategory.allCases) { category in
                        let actions = ShortcutAction.actions(in: category)
                            .filter { shortcuts.binding(for: $0) != nil }
                        if !actions.isEmpty {
                            section(category.rawValue) {
                                ForEach(actions) { action in
                                    row(action.title, isSwitchedOff(action) ? "off" : shortcuts.displayString(for: action))
                                }
                            }
                        }
                    }
                    section("Editing") {
                        ForEach(FixedShortcut.allCases, id: \.self) { item in
                            row(item.title, item.keys)
                        }
                    }
                }
                .padding(20)
            }
            Divider()
            Text("Press / and type part of a name (“cir” for circle). Tab moves through the matches, Return adds it at the pointer. Single keys work when the board has focus, nothing is selected and you aren’t typing; with one item selected, typing writes in it.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        .frame(width: 860, height: 620)
    }

    /// Single-key shortcuts that the switch has turned off.
    private func isSwitchedOff(_ action: ShortcutAction) -> Bool {
        guard !singleKeyShortcuts, action != .quickInsert, action != .showShortcutsKey,
              let binding = shortcuts.binding(for: action) else { return false }
        return !binding.hasCommandOrControl
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
                .padding(.bottom, 2)
            content()
        }
    }

    private func row(_ title: String, _ keys: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(keys)
                .font(.system(.body, design: .rounded).weight(.medium))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
        }
        .font(.callout)
    }
}
