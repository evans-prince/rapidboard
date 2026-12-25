import AppKit
import UniformTypeIdentifiers

/// Dropping images, PDFs, text files and plain text onto the board.
extension CanvasView {
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        canAccept(sender) ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        let point = boardPoint(convert(sender.draggingLocation, from: nil))
        window?.makeFirstResponder(self)

        // A single picture dropped on a plain shape goes inside the shape.
        if let target = itemID(atBoardPoint: point), let shape = editor.item(target), shape.kind == .shape {
            var dropped: Data?
            if let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                                 options: [.urlReadingFileURLsOnly: true]) as? [URL],
               urls.count == 1, let url = urls.first,
               let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) {
                dropped = try? Data(contentsOf: url)
            } else {
                dropped = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff)
            }
            if let data = dropped, editor.fillShape(target, withImage: data) {
                return true
            }
        }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                             options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            editor.insertFiles(urls, at: point)
            return true
        }
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = pasteboard.data(forType: type), editor.insertImage(data: data, at: point) {
                return true
            }
        }
        if let string = pasteboard.string(forType: .string),
           !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var item = editor.makeTextBox(at: point)
            item.text = string
            item.frame.size.height = TextLayout.fittedTextBoxHeight(for: item)
            editor.insert([item], actionName: "Add Text")
            return true
        }
        return false
    }

    private func canAccept(_ sender: NSDraggingInfo) -> Bool {
        let types = sender.draggingPasteboard.types ?? []
        return types.contains(.fileURL) || types.contains(.png) || types.contains(.tiff) || types.contains(.string)
    }
}
