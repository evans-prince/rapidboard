import AppKit
import LinkPresentation

/// Fetches a link's page title and picture for link cards, using Apple's LinkPresentation
/// framework. This loads the linked page from this Mac, so it can be turned off in Settings.
enum LinkPreviews {
    /// Providers kept alive until their fetch finishes. Only touched on the main thread.
    private static var active: [LPMetadataProvider] = []

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: SettingsKeys.fetchLinkPreviews) as? Bool ?? true
    }

    /// Fetches the preview for a link card and updates the card when it arrives.
    static func fetch(for id: UUID, url: URL, editor: BoardEditor) {
        guard isEnabled else { return }
        let provider = LPMetadataProvider()
        provider.timeout = 15
        active.append(provider)
        provider.startFetchingMetadata(for: url) { [weak editor] metadata, _ in
            DispatchQueue.main.async {
                active.removeAll { $0 === provider }
            }
            guard let metadata else { return }
            let title: String? = metadata.title?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let imageProvider = metadata.imageProvider ?? metadata.iconProvider,
                  imageProvider.canLoadObject(ofClass: NSImage.self) else {
                DispatchQueue.main.async {
                    editor?.applyLinkPreview(id: id, title: title, imageData: nil)
                }
                return
            }
            imageProvider.loadObject(ofClass: NSImage.self) { object, _ in
                var data: Data?
                if let image = object as? NSImage, let tiff = image.tiffRepresentation {
                    data = MediaImport.prepareImage(tiff)?.data
                }
                DispatchQueue.main.async {
                    editor?.applyLinkPreview(id: id, title: title, imageData: data)
                }
            }
        }
    }

    /// True for link cards that have a preview to show instead of their text.
    static func hasPreview(_ item: BoardItem) -> Bool {
        item.kind == .card && item.link != nil && (item.linkTitle != nil || item.imageData != nil)
    }

    /// Height of the text area under a preview picture.
    static let captionHeight: CGFloat = 62
}

extension BoardEditor {
    /// Puts a fetched preview on a link card, making room for its picture.
    func applyLinkPreview(id: UUID, title: String?, imageData: Data?) {
        guard let item = item(id), item.kind == .card, item.link != nil else { return }
        let cleanTitle: String? = (title?.isEmpty ?? true) ? nil : title
        guard cleanTitle != nil || imageData != nil else { return }
        liveUpdate { items in
            guard let k = items.firstIndex(where: { $0.id == id }) else { return }
            items[k].linkTitle = cleanTitle
            items[k].imageData = imageData
            items[k].mediaFile = nil
            let center = items[k].frame.center
            let width: CGFloat = 300
            let height: CGFloat = imageData != nil ? width * 0.52 + LinkPreviews.captionHeight : LinkPreviews.captionHeight + 10
            items[k].frame = CGRect(center: center, size: CGSize(width: width, height: height))
        }
    }

    var selectionHasLinkCard: Bool {
        selectedItems.contains { $0.kind == .card && $0.link != nil }
    }

    /// Fetches the previews of the selected link cards again.
    func refreshLinkPreviews() {
        for item in selectedItems where item.kind == .card {
            guard let link = item.link, let url = URL(string: link) else { continue }
            LinkPreviews.fetch(for: item.id, url: url, editor: self)
        }
    }
}
