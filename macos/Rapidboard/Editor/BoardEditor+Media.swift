import AppKit
import PDFKit
import UniformTypeIdentifiers

enum ShareKind {
    case board, pdf, png, scenesPDF

    var title: String {
        switch self {
        case .board: return "Board File (editable in Rapidboard)"
        case .pdf: return "PDF (anyone can view)"
        case .png: return "Image (anyone can view)"
        case .scenesPDF: return "Scenes as PDF (one page per scene)"
        }
    }
}

extension BoardEditor {
    static let itemsPasteboardType = NSPasteboard.PasteboardType("app.rapidboard.items")

    // MARK: - Clipboard

    @discardableResult
    func copySelection() -> Bool {
        var items = selectedItems
        guard !items.isEmpty else { return false }
        let lk = lookup
        for i in items.indices where items[i].isConnector {
            ConnectorGeometry.bakePoints(&items[i], items: lk)
        }
        guard let data = try? JSONEncoder().encode(items) else { return false }

        let text = items.map(Self.plainText).filter { !$0.isEmpty }.joined(separator: "\n\n")
        let png = BoardExporter.pngData(of: board, items: items, transparent: true)

        var types: [NSPasteboard.PasteboardType] = [Self.itemsPasteboardType]
        if !text.isEmpty { types.append(.string) }
        if png != nil { types.append(.png) }

        let pasteboard = NSPasteboard.general
        pasteboard.declareTypes(types, owner: nil)
        pasteboard.setData(data, forType: Self.itemsPasteboardType)
        if !text.isEmpty { pasteboard.setString(text, forType: .string) }
        if let png { pasteboard.setData(png, forType: .png) }
        pasteCount = 0
        return true
    }

    /// Text of an item for the clipboard. Tables become tab-separated rows.
    static func plainText(of item: BoardItem) -> String {
        if item.kind == .table {
            return TableLayout.data(of: item).cells.map { $0.joined(separator: "\t") }.joined(separator: "\n")
        }
        return item.hasText ? item.text : ""
    }

    func cutSelection() {
        if copySelection() {
            deleteSelection(actionName: "Cut")
        }
    }

    /// Pastes board items, images, files or text from the clipboard.
    func paste(at point: CGPoint? = nil) {
        let pasteboard = NSPasteboard.general

        if let data = pasteboard.data(forType: Self.itemsPasteboardType),
           let items = try? JSONDecoder().decode([BoardItem].self, from: data), !items.isEmpty {
            pasteCount += 1
            var delta = CGPoint(x: 24 * CGFloat(pasteCount), y: 24 * CGFloat(pasteCount))
            if let bounds = BoardExporter.contentBounds(of: items, lookup: BoardRenderer.lookup(items)) {
                let target = point ?? visibleCenter
                let shifted = bounds.offsetBy(dx: delta.x, dy: delta.y)
                if point != nil || !shifted.intersects(visibleBoardRect) {
                    delta = target - bounds.center
                }
            }
            insert(Self.cloned(items, offsetBy: delta, lookup: [:]), actionName: "Paste")
            return
        }

        if let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                             options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            insertFiles(urls, at: point)
            return
        }

        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = pasteboard.data(forType: type), insertImage(data: data, at: point) {
                return
            }
        }

        if let string = pasteboard.string(forType: .string),
           !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if insertLink(string, at: point) { return }
            var item = makeTextBox(at: point)
            item.text = string
            item.frame.size.height = TextLayout.fittedTextBoxHeight(for: item)
            insert([item], actionName: "Paste")
            return
        }
        NSSound.beep()
    }

    var canPaste: Bool {
        let types = NSPasteboard.general.types ?? []
        return types.contains(Self.itemsPasteboardType) || types.contains(.fileURL)
            || types.contains(.png) || types.contains(.tiff) || types.contains(.string)
    }

    // MARK: - Images, PDFs, links and files

    /// Adds a link card when `string` is a single web address. Returns false otherwise.
    @discardableResult
    func insertLink(_ string: String, at point: CGPoint?) -> Bool {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(" "), !trimmed.contains("\n"),
              let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host else { return false }
        var item = BoardItem.card(center: freePlacement(near: point ?? visibleCenter))
        item.link = url.absoluteString
        item.text = host.replacingOccurrences(of: "www.", with: "") + "\n" + url.absoluteString
        item.frame.size.height = TextLayout.fittedTextBoxHeight(for: item)
        insert([item], actionName: "Add Link")
        LinkPreviews.fetch(for: item.id, url: url, editor: self)
        return true
    }

    /// Attaches any file. Double-clicking it opens it in its own app.
    @discardableResult
    func insertAttachment(data: Data, name: String, at point: CGPoint?) -> Bool {
        let kind = AttachmentKind.of(fileName: name)
        let isMedia: Bool = kind != .other
        let limitMB: Int = isMedia ? 200 : 50
        guard data.count <= limitMB * 1024 * 1024 else {
            let alert = NSAlert()
            alert.messageText = "“\(name)” is too large to attach"
            alert.informativeText = "Files up to \(limitMB) MB can be attached to a board."
            alert.runModal()
            return false
        }
        let center = freePlacement(near: point ?? visibleCenter)
        var item = BoardItem(kind: .file, frame: CGRect(center: center, size: CGSize(width: 240, height: 64)))
        item.pdfData = data
        item.fileName = name
        switch kind {
        case .video:
            var size = CGSize(width: 400, height: 225)
            if let poster = AttachmentPreviews.shared.poster(for: item) {
                size = MediaImport.displaySize(for: poster.size, maxSide: 420)
            }
            item.frame = CGRect(center: center, size: size)
            item.keepProportions = true
        case .audio:
            item.frame = CGRect(center: center, size: CGSize(width: 300, height: 64))
        case .model:
            item.frame = CGRect(center: center, size: CGSize(width: 260, height: 260))
            item.modelAngles = AttachmentPreviews.defaultModelAngles
        case .other:
            break
        }
        let action: String
        switch kind {
        case .video: action = "Add Video"
        case .audio: action = "Add Audio"
        case .model: action = "Add 3D Model"
        case .other: action = "Attach File"
        }
        insert([item], actionName: action)
        return true
    }

    @discardableResult
    func insertImage(data: Data, at point: CGPoint?) -> Bool {
        guard let prepared = MediaImport.prepareImage(data) else { return false }
        let center = freePlacement(near: point ?? visibleCenter)
        var item = BoardItem(kind: .image, frame: CGRect(center: center, size: prepared.displaySize))
        item.imageData = prepared.data
        // Photos start with rounded corners and a soft shadow, like Freeform. Both can be turned off.
        item.cornerRadius = BoardItem.photoCornerFraction
        item.shadow = true
        InsertStyles.apply(to: &item)
        insert([item], actionName: "Add Image")
        return true
    }

    /// Adds a picture from the image library at a comfortable size.
    func insertSticker(_ sticker: Sticker, at point: CGPoint? = nil) {
        guard let data = StickerLibrary.shared.data(for: sticker) else { return }
        let center = freePlacement(near: point ?? visibleCenter)
        var item = BoardItem(kind: .image, frame: CGRect(center: center, size: CGSize(width: 128, height: 128)))
        item.imageData = data
        insert([item], actionName: "Add \(sticker.title)")
    }

    /// Adds photos chosen in the Photos picker, side by side.
    func insertPhotos(_ photos: [Data]) {
        var point = visibleCenter
        for data in photos where insertImage(data: data, at: point) {
            point.x += 40
            point.y += 40
        }
    }

    @discardableResult
    func insertPDF(data: Data, at point: CGPoint?) -> Bool {
        guard let document = PDFDocument(data: data), let page = document.page(at: 0) else { return false }
        var size = page.bounds(for: .mediaBox).size
        if page.rotation % 180 != 0 {
            size = CGSize(width: size.height, height: size.width)
        }
        let center = freePlacement(near: point ?? visibleCenter)
        var item = BoardItem(kind: .pdf, frame: CGRect(center: center, size: MediaImport.displaySize(for: size, maxSide: 360)))
        item.pdfData = data
        insert([item], actionName: "Add PDF")
        return true
    }

    /// Adds dropped or chosen files: images, PDFs and plain text. Board files open as boards.
    func insertFiles(_ urls: [URL], at point: CGPoint?) {
        var position = point ?? visibleCenter
        for url in urls {
            let ext = url.pathExtension.lowercased()
            if BoardFileFormat.isBoardFile(url) {
                AppState.shared.openSharedBoard(at: url)
                continue
            }
            guard let data = try? Data(contentsOf: url) else { continue }
            var added = false
            if ext == "pdf" {
                added = insertPDF(data: data, at: position)
            } else if insertImage(data: data, at: position) {
                added = true
            } else if ["txt", "md", "markdown", "text"].contains(ext),
                      let string = String(data: data, encoding: .utf8) {
                var item = makeTextBox(at: position)
                item.text = string
                item.frame.size.height = TextLayout.fittedTextBoxHeight(for: item)
                insert([item], actionName: "Add Text")
                added = true
            } else if ext == "webloc", let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
                      let dict = plist as? [String: Any], let link = dict["URL"] as? String {
                added = insertLink(link, at: position)
            } else {
                added = insertAttachment(data: data, name: url.lastPathComponent, at: position)
            }
            if added {
                position = position + CGPoint(x: 36, y: 36)
            }
        }
    }

    func insertMediaWithPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.item]
        panel.prompt = "Insert"
        panel.begin { [weak self] response in
            guard response == .OK, let self else { return }
            self.insertFiles(panel.urls, at: nil)
        }
    }

    // MARK: - Export, share and print

    /// Writes the board, as a board file, PDF or PNG, to a temporary folder.
    func temporaryFile(_ kind: ShareKind) -> URL? {
        canvas?.endTextEditing()
        saveNow()
        return ShareFiles.write(snapshot, as: kind)
    }

    /// Shows the macOS share menu (AirDrop, Messages, Mail, WhatsApp and more).
    func share(_ kind: ShareKind) {
        guard let url = temporaryFile(kind) else { return }
        SharingHelper.presentPicker(for: [url])
    }

    func exportWithPanel(_ kind: ShareKind) {
        canvas?.endTextEditing()
        let board = snapshot
        guard let data = ShareFiles.data(for: board, as: kind) else {
            if kind == .scenesPDF {
                let alert = NSAlert()
                alert.messageText = "This board has no scenes yet"
                alert.informativeText = "Add a scene with the star button at the bottom left of the board."
                alert.runModal()
            } else {
                ShareFiles.showEmptyBoardAlert()
            }
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = ShareFiles.baseName(for: board) + "." + ShareFiles.fileExtension(kind)
        panel.allowedContentTypes = [ShareFiles.contentType(kind)]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    /// Prints the whole board on one page, scaled to fit, or one page per scene.
    func printBoard(scenes: Bool = false) {
        canvas?.endTextEditing()
        let pdf: Data? = scenes ? BoardExporter.scenesPDFData(of: snapshot) : BoardExporter.pdfData(of: snapshot)
        guard let data = pdf, let document = PDFDocument(data: data) else {
            if scenes {
                let alert = NSAlert()
                alert.messageText = "This board has no scenes yet"
                alert.informativeText = "Add a scene with the star button at the bottom left of the board."
                alert.runModal()
            } else {
                ShareFiles.showEmptyBoardAlert()
            }
            return
        }
        let info = NSPrintInfo.shared
        info.horizontalPagination = .fit
        info.verticalPagination = .fit
        if let operation = document.printOperation(for: info, scalingMode: .pageScaleToFit, autoRotate: true) {
            operation.jobTitle = board.title
            if let window = canvas?.window {
                operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
            } else {
                operation.run()
            }
        }
    }
}

/// Builds the files that leave Rapidboard: the editable board file, and PDF
/// and PNG copies that anyone can open on a phone or another computer.
enum ShareFiles {
    static func data(for board: Board, as kind: ShareKind) -> Data? {
        switch kind {
        case .board: return try? BoardFileFormat.encode(board)
        case .pdf: return BoardExporter.pdfData(of: board)
        case .png: return BoardExporter.pngData(of: board)
        case .scenesPDF: return BoardExporter.scenesPDFData(of: board)
        }
    }

    static func fileExtension(_ kind: ShareKind) -> String {
        switch kind {
        case .board: return BoardFileFormat.fileExtension
        case .pdf: return "pdf"
        case .png: return "png"
        case .scenesPDF: return "pdf"
        }
    }

    static func contentType(_ kind: ShareKind) -> UTType {
        switch kind {
        case .board: return .rapidboard
        case .pdf: return .pdf
        case .png: return .png
        case .scenesPDF: return .pdf
        }
    }

    static func baseName(for board: Board) -> String {
        let name = BoardFileFormat.fileName(for: board.title)
        return String(name.dropLast(BoardFileFormat.fileExtension.count + 1))
    }

    /// Writes the file to a new temporary folder and returns its URL, or shows why it couldn't.
    static func write(_ board: Board, as kind: ShareKind) -> URL? {
        guard let data = data(for: board, as: kind) else {
            showEmptyBoardAlert()
            return nil
        }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("RapidboardShare", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(baseName(for: board)).appendingPathExtension(fileExtension(kind))
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            NSAlert(error: error).runModal()
            return nil
        }
    }

    static func showEmptyBoardAlert() {
        let alert = NSAlert()
        alert.messageText = "There’s nothing on this board yet"
        alert.informativeText = "Add something to the board first."
        alert.runModal()
    }
}

/// Presents the system share menu next to the pointer, or at the top right of
/// the window when the pointer is elsewhere (for example after a shortcut).
enum SharingHelper {
    private static var currentPicker: NSSharingServicePicker?

    static func presentPicker(for items: [Any]) {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow, let view = window.contentView else { return }
        var point = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        if !view.bounds.contains(point) {
            point = CGPoint(x: view.bounds.maxX - 60, y: view.isFlipped ? 10 : view.bounds.maxY - 10)
        }
        let picker = NSSharingServicePicker(items: items)
        currentPicker = picker
        picker.show(relativeTo: CGRect(x: point.x - 1, y: point.y - 1, width: 2, height: 2),
                    of: view, preferredEdge: .minY)
    }
}
