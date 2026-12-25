import AppKit
import SwiftUI

/// The shape library: search or pick a category, then click a shape to add it.
struct ShapeLibraryView: View {
    @ObservedObject var editor: BoardEditor
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    /// The selected category; empty means all shapes.
    @State private var category: String? = ""

    private let library = ShapeLibrary.shared
    private let columns = Array(repeating: GridItem(.fixed(72), spacing: 8), count: 8)
    private static let fill = NSColor(srgbRed: 0.384, green: 0.702, blue: 0.925, alpha: 1)

    private var shown: [LibraryIcon] {
        let chosen: String? = (category ?? "").isEmpty ? nil : category
        return library.search(query, in: chosen)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 0) {
                categoryList
                Divider()
                grid
            }
            Divider()
            footer
        }
        .frame(width: 860, height: 560)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Shape Library")
                .font(.headline)
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search shapes", text: $query)
                    .textFieldStyle(.plain)
                    .frame(width: 220)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
        }
        .padding(14)
    }

    private var categoryList: some View {
        List(selection: $category) {
            Text("All Shapes")
                .tag("")
            ForEach(library.categories, id: \.self) { name in
                Text(name.capitalized)
                    .tag(name)
            }
        }
        .listStyle(.sidebar)
        .frame(width: 190)
    }

    private var grid: some View {
        let icons = shown
        return Group {
            if icons.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(icons) { icon in
                            iconButton(icon)
                        }
                    }
                    .padding(12)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func iconButton(_ icon: LibraryIcon) -> some View {
        Button {
            editor.addLibraryShape(icon)
            dismiss()
        } label: {
            VStack(spacing: 4) {
                Image(nsImage: ShapeLibrary.image(for: icon.shape, size: 36, color: Self.fill))
                Text(icon.title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(width: 72, height: 66)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(icon.title)
    }

    private var footer: some View {
        HStack {
            Text("\(shown.count) shapes. Shapes from Phosphor Icons, MIT License.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Done") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(12)
    }
}
