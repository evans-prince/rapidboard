import AppKit
import UniformTypeIdentifiers
import CoreImage
import Vision

// MARK: - Recently used shapes

/// The shapes, lines and library shapes added most recently, newest first,
/// for the "recent" tiles in the shape picker. Kept between launches.
enum RecentShapes {
    private static let key = "recentShapes"
    private static let limit = 8

    /// Keys look like "shape:oval", "library:camel", "line", "arrow" or "curve".
    static var keys: [String] {
        UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    static func record(_ entry: String) {
        var list = keys.filter { $0 != entry }
        list.insert(entry, at: 0)
        if list.count > limit { list.removeLast(list.count - limit) }
        UserDefaults.standard.set(list, forKey: key)
    }
}

// MARK: - Styles for new items

/// A saved look that new shapes, sticky notes or text boxes start with
/// (Format > Save Style for New Items, like Freeform's insert styles).
struct InsertStyle: Codable {
    var fill: RGBA?
    var stroke: RGBA?
    var strokeWidth: CGFloat
    var dashed: Bool
    var dotted: Bool
    var shadow: Bool
    var opacity: CGFloat
    var textStyle: TextStyle
    /// For photos: rounded corners and the mask shape.
    var cornerRadius: CGFloat? = nil
    var maskShape: ShapeKind? = nil
}

enum InsertStyles {
    /// Which saved style an item kind uses, or nil when it has none.
    static func slot(for kind: ItemKind) -> String? {
        switch kind {
        case .shape: return "shape"
        case .sticky: return "sticky"
        case .text: return "text"
        case .image: return "image"
        default: return nil
        }
    }

    private static func defaultsKey(_ slot: String) -> String { "insertStyle." + slot }

    static func style(for kind: ItemKind) -> InsertStyle? {
        guard let slot = slot(for: kind),
              let data = UserDefaults.standard.data(forKey: defaultsKey(slot)) else { return nil }
        return try? JSONDecoder().decode(InsertStyle.self, from: data)
    }

    static func save(from item: BoardItem) {
        guard let slot = slot(for: item.kind) else { return }
        let style = InsertStyle(fill: item.fill, stroke: item.stroke, strokeWidth: item.strokeWidth,
                                dashed: item.dashed, dotted: item.dotted, shadow: item.shadow,
                                opacity: item.opacity, textStyle: item.textStyle,
                                cornerRadius: item.cornerRadius, maskShape: item.maskShape)
        if let data = try? JSONEncoder().encode(style) {
            UserDefaults.standard.set(data, forKey: defaultsKey(slot))
        }
    }

    static func reset(_ kind: ItemKind) {
        guard let slot = slot(for: kind) else { return }
        UserDefaults.standard.removeObject(forKey: defaultsKey(slot))
    }

    static func hasStyle(for kind: ItemKind) -> Bool {
        style(for: kind) != nil
    }

    /// Gives a new item the saved look for its kind, if one was saved.
    static func apply(to item: inout BoardItem) {
        guard let style = style(for: item.kind) else { return }
        if item.kind == .image {
            item.shadow = style.shadow
            item.cornerRadius = style.cornerRadius
            item.maskShape = style.maskShape
            item.stroke = style.stroke
            item.strokeWidth = style.strokeWidth
            item.opacity = style.opacity
            return
        }
        if item.kind == .sticky {
            // The note color stays the one picked in the toolbar.
        } else {
            item.fill = style.fill
            item.stroke = style.stroke
        }
        item.strokeWidth = style.strokeWidth
        item.dashed = style.dashed
        item.dotted = style.dotted
        item.shadow = style.shadow
        item.opacity = style.opacity
        item.textStyle = style.textStyle
    }
}

// MARK: - Combining shapes

enum ShapeOperation: String, CaseIterable, Identifiable {
    case unite, intersect, subtract, exclude

    var id: String { rawValue }

    var title: String {
        switch self {
        case .unite: return "Unite"
        case .intersect: return "Intersect"
        case .subtract: return "Subtract"
        case .exclude: return "Exclude"
        }
    }

    var symbolName: String {
        switch self {
        case .unite: return "square.on.square"
        case .intersect: return "square.on.square.intersection.dashed"
        case .subtract: return "square.on.square.dashed"
        case .exclude: return "square.on.square.squareshape.controlhandles"
        }
    }
}

extension BoardEditor {
    /// Selected shapes (not lines, notes or pictures) in board order, back to front.
    private var selectedShapes: [BoardItem] {
        board.items.filter { selection.contains($0.id) && $0.kind == .shape && !$0.locked }
    }

    var canCombineShapes: Bool { selectedShapes.count >= 2 }

    var canBreakApart: Bool {
        guard selectedShapes.count == 1, let item = selectedShapes.first else { return false }
        return Self.boardPath(of: item).componentsSeparated(using: .winding).count > 1
    }

    /// The outline of a shape item in board coordinates, with its rotation applied.
    static func boardPath(of item: BoardItem) -> CGPath {
        let base: CGPath = ShapePaths.path(for: item)
        guard item.rotation != 0 else { return base }
        let c: CGPoint = item.frame.center
        var transform = CGAffineTransform(translationX: c.x, y: c.y)
            .rotated(by: item.rotation)
            .translatedBy(x: -c.x, y: -c.y)
        return base.copy(using: &transform) ?? base
    }

    /// A shape item whose outline is `path` (in board coordinates), styled like `template`.
    static func customShape(_ path: CGPath, like template: BoardItem, evenOdd: Bool) -> BoardItem? {
        let box: CGRect = path.boundingBoxOfPath
        guard box.width > 0.5, box.height > 0.5 else { return nil }
        var shift = CGAffineTransform(translationX: -box.minX, y: -box.minY)
        let local: CGPath = path.copy(using: &shift) ?? path
        let svg: String = SVGPath.string(from: local)
        var item = template
        item.id = UUID()
        item.groupID = nil
        item.rotation = 0
        item.frame = box
        item.text = ""
        item.cornerRadius = nil
        item.tail = nil
        item.points = nil
        item.shape = .rectangle
        let side: CGFloat = max(box.width, box.height)
        item.libraryShape = LibraryShape(name: "custom-" + item.id.uuidString, viewBox: side, paths: [svg],
                                         bounds: CGRect(origin: .zero, size: box.size),
                                         evenOdd: evenOdd ? true : nil)
        return item
    }

    /// Unite, Intersect, Subtract or Exclude the selected shapes into one shape.
    /// Subtract cuts the shapes in front out of the one at the back.
    func combineShapes(_ operation: ShapeOperation) {
        let shapes = selectedShapes
        guard shapes.count >= 2, let back = shapes.first else { NSSound.beep(); return }
        canvas?.endTextEditing()
        var result: CGPath = Self.boardPath(of: back)
        for item in shapes.dropFirst() {
            let other: CGPath = Self.boardPath(of: item)
            switch operation {
            case .unite: result = result.union(other, using: .winding)
            case .intersect: result = result.intersection(other, using: .winding)
            case .subtract: result = result.subtracting(other, using: .winding)
            case .exclude: result = result.symmetricDifference(other, using: .winding)
            }
        }
        guard let combined = Self.customShape(result, like: back, evenOdd: false) else {
            NSSound.beep()
            return
        }
        let removed = Set(shapes.map(\.id))
        modify(operation.title + " Shapes") { items in
            let firstIndex: Int? = items.firstIndex(where: { removed.contains($0.id) })
            let insertAt: Int = firstIndex ?? items.count
            items.removeAll { removed.contains($0.id) }
            items.insert(combined, at: min(insertAt, items.count))
        }
        selection = [combined.id]
    }

    /// Splits a shape made of separate pieces into one shape per piece.
    func breakApart() {
        guard let item = selectedShapes.first, selectedShapes.count == 1 else { NSSound.beep(); return }
        let pieces: [CGPath] = Self.boardPath(of: item).componentsSeparated(using: .winding)
        guard pieces.count > 1 else { NSSound.beep(); return }
        var created: [BoardItem] = []
        for piece in pieces {
            if let shape = Self.customShape(piece, like: item, evenOdd: false) {
                created.append(shape)
            }
        }
        guard !created.isEmpty else { return }
        let id = item.id
        modify("Break Apart") { items in
            guard let index = items.firstIndex(where: { $0.id == id }) else { return }
            items.remove(at: index)
            items.insert(contentsOf: created, at: index)
        }
        selection = Set(created.map(\.id))
    }

    // MARK: Points and sides

    /// The number of points or sides of the selected star or polygon, if one is selected.
    var selectedPointCount: Int? {
        guard let item = selectedItems.first(where: { $0.hasAdjustablePoints }) else { return nil }
        if let points = item.points { return points }
        switch item.shape {
        case .star, .pentagon: return 5
        case .hexagon: return 6
        case .octagon: return 8
        default: return nil
        }
    }

    func setPointCount(_ count: Int) {
        let n: Int = max(3, min(40, count))
        modifySelected("Change Points", coalesceKey: "points") { item in
            if item.hasAdjustablePoints { item.points = n }
        }
    }

    // MARK: Proportions

    var selectionConstrainsProportions: Bool {
        let items = selectedItems.filter { !$0.isConnector }
        return !items.isEmpty && items.allSatisfy(\.keepsAspectRatio)
    }

    /// Arrange > Constrain Proportions: resizing keeps the shape's proportions.
    func toggleConstrainProportions() {
        let on = !selectionConstrainsProportions
        modifySelected(on ? "Constrain Proportions" : "Free Proportions") { item in
            if !item.isConnector { item.keepProportions = on }
        }
    }

    // MARK: Pictures

    var selectionHasImage: Bool { selectedItems.contains { $0.kind == .image } }

    var selectedMaskShape: ShapeKind? {
        selectedItems.first { $0.kind == .image }?.maskShape
    }

    /// The shapes offered for Mask with Shape.
    static let maskShapes: [ShapeKind] = [.roundedRectangle, .oval, .capsule, .triangle, .diamond,
                                          .pentagon, .hexagon, .star, .heart, .speechBubble]

    /// Cuts the selected pictures to a shape, or shows them whole again with nil.
    func setMaskShape(_ shape: ShapeKind?) {
        modifySelected(shape == nil ? "Remove Mask" : "Mask with Shape") { item in
            if item.kind == .image { item.maskShape = shape }
        }
    }

    /// Takes the background out of the selected pictures, leaving the main subject
    /// on a transparent background. Uses the Vision framework on this Mac, offline.
    func removeBackgroundFromSelection() {
        let targets = selectedItems.filter { $0.kind == .image && $0.imageData != nil && !$0.locked }
        guard !targets.isEmpty else { NSSound.beep(); return }
        let inputs: [(UUID, Data)] = targets.compactMap { (item: BoardItem) -> (UUID, Data)? in
            guard let data = item.imageData else { return nil }
            return (item.id, data)
        }
        DispatchQueue.global(qos: .userInitiated).async {
            var outputs: [UUID: Data] = [:]
            for (id, data) in inputs {
                if let cut = BackgroundRemover.removeBackground(from: data) {
                    outputs[id] = cut
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard !outputs.isEmpty else {
                    NSSound.beep()
                    return
                }
                self.modify("Remove Background") { items in
                    for i in items.indices {
                        if let data = outputs[items[i].id] {
                            items[i].imageData = data
                            items[i].mediaFile = nil
                        }
                    }
                }
                self.canvas?.needsDisplay = true
            }
        }
    }

    // MARK: Lists

    /// Turns each line of the selected items' text into a bulleted or numbered list item,
    /// or back to plain lines when they already are.
    func toggleList(numbered: Bool) {
        canvas?.endTextEditing()
        let targets = selectedItems.filter { $0.hasText && !$0.text.isEmpty }
        guard !targets.isEmpty else { NSSound.beep(); return }
        let allListed = targets.allSatisfy { TextLists.isList($0.text, numbered: numbered) }
        modifySelected(numbered ? "Numbered List" : "Bulleted List") { item in
            guard item.hasText, !item.text.isEmpty else { return }
            let plain = TextLists.plain(item.text)
            item.text = allListed ? plain : TextLists.listed(plain, numbered: numbered)
            if !allListed && item.textStyle.alignment == .center { item.textStyle.alignment = .left }
        }
    }

    // MARK: Styles for new items

    var canSaveInsertStyle: Bool {
        selectedItems.count == 1 && InsertStyles.slot(for: selectedItems[0].kind) != nil
    }

    func saveInsertStyle() {
        guard let item = selectedItems.first, canSaveInsertStyle else { return }
        InsertStyles.save(from: item)
    }

    func resetInsertStyles() {
        InsertStyles.reset(.shape)
        InsertStyles.reset(.sticky)
        InsertStyles.reset(.text)
        InsertStyles.reset(.image)
    }

    // MARK: More picture options

    var selectionHasRoundedImage: Bool {
        selectedItems.contains { $0.kind == .image && ($0.cornerRadius ?? 0) > 0 }
    }

    /// Format > Image > Rounded Corners, on or off.
    func toggleImageCorners() {
        let on = !selectionHasRoundedImage
        modifySelected(on ? "Round Corners" : "Square Corners") { item in
            if item.kind == .image { item.cornerRadius = on ? BoardItem.photoCornerFraction : nil }
        }
    }

    func cropSelectedImage() {
        guard let item = selectedItems.first(where: { $0.kind == .image && !$0.locked }) else { NSSound.beep(); return }
        cropItemID = item.id
    }

    /// Shows the selected pictures at their own size again.
    func originalImageSize() {
        modifySelected("Original Size") { item in
            guard item.kind == .image, let image = ImageCache.shared.image(for: item) else { return }
            let size = MediaImport.displaySize(for: image.size, maxSide: 4000)
            item.frame = CGRect(center: item.frame.center, size: size)
        }
    }

    /// Puts another picture in place of the selected one, keeping its place, width and look.
    func replaceImageWithPanel() {
        guard let item = selectedItems.first(where: { $0.kind == .image }) else { NSSound.beep(); return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.prompt = "Replace"
        let id = item.id
        panel.begin { [weak self] response in
            guard response == .OK, let self, let url = panel.url, let data = try? Data(contentsOf: url),
                  let prepared = MediaImport.prepareImage(data) else { return }
            self.modify("Replace Image") { items in
                guard let k = items.firstIndex(where: { $0.id == id }) else { return }
                let width = items[k].frame.width
                let ratio: CGFloat = prepared.displaySize.height / max(prepared.displaySize.width, 1)
                items[k].imageData = prepared.data
                items[k].mediaFile = nil
                items[k].frame = CGRect(center: items[k].frame.center, size: CGSize(width: width, height: width * ratio))
            }
        }
    }

    /// Dropping a picture on a plain shape puts the picture inside that shape, as in Freeform.
    @discardableResult
    func fillShape(_ id: UUID, withImage data: Data) -> Bool {
        guard let shape = item(id), shape.kind == .shape, shape.libraryShape == nil, shape.outline == nil,
              let kind = shape.shape, !shape.locked, let prepared = MediaImport.prepareImage(data) else { return false }
        var picture = BoardItem(kind: .image, frame: shape.frame)
        picture.rotation = shape.rotation
        picture.groupID = shape.groupID
        picture.imageData = prepared.data
        picture.maskShape = kind == .rectangle ? nil : kind
        if kind == .roundedRectangle { picture.maskShape = nil; picture.cornerRadius = shape.cornerRadius ?? ShapePaths.defaultCornerFraction }
        picture.stroke = shape.stroke
        picture.strokeWidth = shape.strokeWidth
        modify("Fill Shape with Image") { items in
            guard let k = items.firstIndex(where: { $0.id == id }) else { return }
            items[k] = picture
        }
        selection = [picture.id]
        return true
    }

    // MARK: Text placement

    private var autosizableItems: [BoardItem] {
        selectedItems.filter { $0.kind == .sticky || $0.kind == .shape }
    }

    var canAutosizeText: Bool { !autosizableItems.isEmpty }

    var selectionAutosizesText: Bool {
        let items = autosizableItems
        return !items.isEmpty && items.allSatisfy { $0.autosizeText != false }
    }

    /// Format > Text > Autosize Text: text shrinks to fit its note or shape, or keeps its size.
    func toggleAutosizeText() {
        let on = !selectionAutosizesText
        modifySelected(on ? "Autosize Text" : "Fixed Text Size") { item in
            guard item.kind == .sticky || item.kind == .shape else { return }
            if !on {
                // Keep the size the text has now, so turning this off changes nothing you see.
                item.textStyle.fontSize = TextLayout.effectiveFontSize(for: item).rounded()
            }
            item.autosizeText = on ? nil : false
        }
    }

    var selectedTextVertical: String {
        autosizableItems.first?.textVertical ?? "middle"
    }

    /// Puts the text of notes and shapes at the top, middle or bottom.
    func setTextVertical(_ place: String) {
        modifySelected("Text Position") { item in
            guard item.kind == .sticky || item.kind == .shape else { return }
            item.textVertical = place == "middle" ? nil : place
        }
    }

    // MARK: Lines

    var selectionHasLine: Bool { selectedItems.contains { $0.isConnector } }

    /// Format > Shapes and Lines > Toggle Line Type: straight, then right angle, then curved.
    func toggleLineType() {
        modifySelected("Change Line Type") { item in
            guard var data = item.connector else { return }
            switch data.style {
            case .straight: data.style = .elbow
            case .elbow: data.style = .curved
            case .curved: data.style = .straight
            }
            data.bend = nil
            item.connector = data
        }
    }
}

// MARK: - Lists in text

enum TextLists {
    static let bullet = "\u{2022} "

    private static func lines(_ text: String) -> [String] {
        text.components(separatedBy: "\n")
    }

    /// The length of a list marker at the start of `line` ("• " or "12. "), or 0.
    static func markerLength(_ line: String) -> Int {
        if line.hasPrefix(bullet) { return bullet.count }
        var digits = 0
        for ch in line {
            if ch.isNumber && ch.isASCII { digits += 1 } else { break }
        }
        guard digits > 0, digits < 4 else { return 0 }
        let rest = line.dropFirst(digits)
        return rest.hasPrefix(". ") ? digits + 2 : 0
    }

    static func isList(_ text: String, numbered: Bool) -> Bool {
        let filled = lines(text).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !filled.isEmpty else { return false }
        return filled.allSatisfy { line in
            let length = markerLength(line)
            guard length > 0 else { return false }
            return numbered ? !line.hasPrefix(bullet) : line.hasPrefix(bullet)
        }
    }

    static func plain(_ text: String) -> String {
        lines(text).map { line -> String in
            String(line.dropFirst(markerLength(line)))
        }.joined(separator: "\n")
    }

    static func listed(_ text: String, numbered: Bool) -> String {
        var number = 0
        var result: [String] = []
        for line in lines(text) {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                result.append(line)
                continue
            }
            number += 1
            let marker: String = numbered ? "\(number). " : bullet
            result.append(marker + line)
        }
        return result.joined(separator: "\n")
    }
}

// MARK: - Background removal

enum BackgroundRemover {
    /// PNG data of the picture with everything but its main subject made transparent,
    /// or nil when Vision finds no subject.
    static func removeBackground(from data: Data) -> Data? {
        let options: [CIImageOption: Any] = [.applyOrientationProperty: true]
        guard let input = CIImage(data: data, options: options) else { return nil }
        let handler = VNImageRequestHandler(ciImage: input, options: [:])
        let request = VNGenerateForegroundInstanceMaskRequest()
        do {
            try handler.perform([request])
            guard let observation = request.results?.first else { return nil }
            let buffer = try observation.generateMaskedImage(ofInstances: observation.allInstances,
                                                              from: handler,
                                                              croppedToInstancesExtent: false)
            let output = CIImage(cvPixelBuffer: buffer)
            let context = CIContext()
            guard let cgImage = context.createCGImage(output, from: output.extent) else { return nil }
            let rep = NSBitmapImageRep(cgImage: cgImage)
            return rep.representation(using: .png, properties: [:])
        } catch {
            return nil
        }
    }
}
