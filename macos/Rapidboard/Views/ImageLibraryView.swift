import AppKit
import SwiftUI

/// The image library: pictures that come with Rapidboard, plus buttons for your
/// own photos and image files. Everything works offline.
struct ImageLibraryView: View {
    @ObservedObject var editor: BoardEditor
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    /// The selected category; empty means all pictures.
    @State private var category: String? = ""

    private let library = StickerLibrary.shared
    private let columns = Array(repeating: GridItem(.fixed(64), spacing: 8), count: 9)

    private var shown: [Sticker] {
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
        .frame(width: 900, height: 580)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Gallery")
                .font(.headline)
            Button {
                dismiss()
                editor.showPhotosPicker = true
            } label: {
                Label("Photos…", systemImage: "photo.on.rectangle")
            }
            Button {
                dismiss()
                editor.insertMediaWithPanel()
            } label: {
                Label("Image File…", systemImage: "folder")
            }
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search pictures", text: $query)
                    .textFieldStyle(.plain)
                    .frame(width: 200)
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
            Text("All Pictures")
                .tag("")
            ForEach(library.categories, id: \.self) { name in
                Text(name)
                    .tag(name)
            }
        }
        .listStyle(.sidebar)
        .frame(width: 190)
    }

    private var grid: some View {
        let stickers = shown
        return Group {
            if stickers.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(stickers) { sticker in
                            StickerTile(sticker: sticker) {
                                editor.insertSticker(sticker)
                                dismiss()
                            }
                        }
                    }
                    .padding(12)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        HStack {
            Text("\(shown.count) pictures. Emoji graphics from Twemoji, CC-BY 4.0.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Done") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(12)
    }
}

private struct StickerTile: View {
    let sticker: Sticker
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if let image = StickerLibrary.shared.image(for: sticker) {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .padding(8)
                } else {
                    Image(systemName: "photo")
                }
            }
            .frame(width: 64, height: 64)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(sticker.title)
    }
}
