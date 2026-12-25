import CoreGraphics
import Foundation

// MARK: - Kinds

enum ItemKind: String, Codable {
    case sticky, text, shape, image, pdf, drawing, connector, card, table, file
}

enum ShapeKind: String, Codable, CaseIterable, Identifiable {
    // Basic
    case rectangle, roundedRectangle, oval, diamond, triangle, rightTriangle
    case parallelogram, trapezoid, pentagon, hexagon, octagon, capsule
    // Arrows
    case blockArrow, arrowLeft, arrowUp, arrowDown, doubleArrow, chevron
    // Symbols
    case star, heart, plus, lightning, cloud, speechBubble
    // Flowchart
    case document, cylinder

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rectangle: return "Rectangle"
        case .roundedRectangle: return "Rounded Rectangle"
        case .oval: return "Oval"
        case .diamond: return "Diamond"
        case .triangle: return "Triangle"
        case .rightTriangle: return "Right Triangle"
        case .parallelogram: return "Parallelogram"
        case .trapezoid: return "Trapezoid"
        case .pentagon: return "Pentagon"
        case .hexagon: return "Hexagon"
        case .octagon: return "Octagon"
        case .capsule: return "Capsule"
        case .blockArrow: return "Arrow Right"
        case .arrowLeft: return "Arrow Left"
        case .arrowUp: return "Arrow Up"
        case .arrowDown: return "Arrow Down"
        case .doubleArrow: return "Double Arrow"
        case .chevron: return "Chevron"
        case .star: return "Star"
        case .heart: return "Heart"
        case .plus: return "Plus"
        case .lightning: return "Lightning"
        case .cloud: return "Cloud"
        case .speechBubble: return "Speech Bubble"
        case .document: return "Document"
        case .cylinder: return "Database"
        }
    }

    /// Groups for the shape picker.
    static let categories: [(name: String, shapes: [ShapeKind])] = [
        ("Basic", [.rectangle, .roundedRectangle, .oval, .diamond, .triangle, .rightTriangle,
                   .parallelogram, .trapezoid, .pentagon, .hexagon, .octagon, .capsule]),
        ("Arrows", [.blockArrow, .arrowLeft, .arrowUp, .arrowDown, .doubleArrow, .chevron]),
        ("Symbols", [.star, .heart, .plus, .lightning, .cloud, .speechBubble]),
        ("Flowchart", [.rectangle, .diamond, .capsule, .parallelogram, .document, .cylinder])
    ]

    /// An SF Symbol close to the shape, used where a drawn icon isn't available.
    var symbolName: String {
        switch self {
        case .rectangle, .parallelogram, .trapezoid, .document: return "rectangle"
        case .roundedRectangle: return "app"
        case .capsule: return "capsule"
        case .oval: return "circle"
        case .diamond: return "diamond"
        case .triangle, .rightTriangle: return "triangle"
        case .star: return "star"
        case .pentagon: return "pentagon"
        case .hexagon, .octagon: return "hexagon"
        case .speechBubble: return "bubble.left"
        case .blockArrow: return "arrow.right"
        case .arrowLeft: return "arrow.left"
        case .arrowUp: return "arrow.up"
        case .arrowDown: return "arrow.down"
        case .doubleArrow: return "arrow.left.and.right"
        case .chevron: return "chevron.right"
        case .heart: return "heart"
        case .plus: return "plus"
        case .lightning: return "bolt"
        case .cloud: return "cloud"
        case .cylinder: return "cylinder"
        }
    }

    var defaultSize: CGSize {
        switch self {
        case .blockArrow, .arrowLeft, .doubleArrow: return CGSize(width: 180, height: 100)
        case .arrowUp, .arrowDown: return CGSize(width: 100, height: 160)
        case .speechBubble, .cloud: return CGSize(width: 180, height: 130)
        case .rectangle, .roundedRectangle, .parallelogram, .trapezoid, .document: return CGSize(width: 180, height: 120)
        case .capsule: return CGSize(width: 180, height: 80)
        case .cylinder: return CGSize(width: 130, height: 160)
        default: return CGSize(width: 140, height: 140)
        }
    }
}

enum TextAlignmentOption: String, Codable, CaseIterable {
    case left, center, right
}

// MARK: - Text style

struct TextStyle: Hashable {
    /// Font family name, or nil for the system font.
    var fontFamily: String? = nil
    var fontSize: CGFloat = 18
    var bold = false
    var italic = false
    var underline = false
    var strikethrough = false
    var alignment: TextAlignmentOption = .center
    var color: RGBA = Palette.black
}

extension TextStyle: Codable {
    enum CodingKeys: String, CodingKey {
        case fontFamily, fontSize, bold, italic, underline, strikethrough, alignment, color
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fontFamily = c.optionalValue(.fontFamily)
        fontSize = c.value(.fontSize, default: 18)
        bold = c.value(.bold, default: false)
        italic = c.value(.italic, default: false)
        underline = c.value(.underline, default: false)
        strikethrough = c.value(.strikethrough, default: false)
        alignment = c.value(.alignment, default: .center)
        color = c.value(.color, default: Palette.black)
    }
}

// MARK: - Connectors

enum ConnectorSide: String, Codable, CaseIterable {
    case top, right, bottom, left

    /// Unit vector pointing out of the side, before item rotation.
    var outward: CGPoint {
        switch self {
        case .top: return CGPoint(x: 0, y: -1)
        case .right: return CGPoint(x: 1, y: 0)
        case .bottom: return CGPoint(x: 0, y: 1)
        case .left: return CGPoint(x: -1, y: 0)
        }
    }
}

/// One end of a connector. When `itemID` and `side` are set the end follows
/// that item; otherwise it sits at `point` on the board.
struct ConnectorEnd: Codable, Equatable {
    var itemID: UUID?
    var side: ConnectorSide?
    var point: CGPoint

    var isAttached: Bool { itemID != nil && side != nil }

    static func free(_ point: CGPoint) -> ConnectorEnd {
        ConnectorEnd(itemID: nil, side: nil, point: point)
    }
}

enum ConnectorStyle: String, Codable, CaseIterable {
    case straight, curved, elbow

    var title: String {
        switch self {
        case .straight: return "Straight"
        case .curved: return "Curved"
        case .elbow: return "Right Angle"
        }
    }
}

enum ArrowHead: String, Codable, CaseIterable {
    case none, arrow, triangle, circle

    var title: String {
        switch self {
        case .none: return "None"
        case .arrow: return "Arrow"
        case .triangle: return "Filled Arrow"
        case .circle: return "Dot"
        }
    }
}

struct ConnectorData: Codable, Equatable {
    var start: ConnectorEnd
    var end: ConnectorEnd
    var style: ConnectorStyle
    var startHead: ArrowHead
    var endHead: ArrowHead
    /// For curved lines: how far the middle of the line is pulled from the
    /// midpoint of a straight line, in board points. Nil means the default curve.
    var bend: CGPoint? = nil
}

// MARK: - Library shapes

/// A shape from the shape library, kept as SVG path data so any app can draw it.
struct LibraryShape: Codable, Equatable {
    /// The library's name for the shape, such as "bird".
    var name: String
    /// Size of the square the paths are drawn in (the SVG viewBox), usually 256.
    var viewBox: CGFloat
    /// SVG path data, filled with the item's fill color using the nonzero rule.
    var paths: [String]
    /// The part of the viewBox the outline fills. When set, that part is stretched to the
    /// item's frame, so the frame fits the shape tightly. Older files leave it out.
    var bounds: CGRect? = nil
    /// Fill rule: true for even-odd (used by combined shapes with holes).
    var evenOdd: Bool? = nil
}

// MARK: - Drawings

struct InkStroke: Codable, Equatable {
    /// Points in the drawing's base coordinate space (0...baseSize).
    var points: [CGPoint]
    var color: RGBA
    var width: CGFloat
    var isHighlighter: Bool
    /// The drawing tool's look. Nil means pen (or highlighter when `isHighlighter`).
    var brush: InkBrush? = nil
}

/// The kinds of drawing tool, each with its own look.
enum InkBrush: String, Codable, CaseIterable, Identifiable {
    case pen, monoline, marker, pencil, crayon, fountainPen, watercolor, highlighter

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pen: return "Pen"
        case .monoline: return "Monoline"
        case .marker: return "Marker"
        case .pencil: return "Pencil"
        case .crayon: return "Crayon"
        case .fountainPen: return "Fountain Pen"
        case .watercolor: return "Watercolor"
        case .highlighter: return "Highlighter"
        }
    }

    var symbolName: String {
        switch self {
        case .pen: return "pencil.tip"
        case .monoline: return "pencil.line"
        case .marker: return "highlighter"
        case .pencil: return "pencil"
        case .crayon: return "pencil.and.scribble"
        case .fountainPen: return "pencil.and.outline"
        case .watercolor: return "paintbrush.pointed"
        case .highlighter: return "highlighter"
        }
    }

    /// The five widths offered for this tool, thinnest first.
    var widths: [CGFloat] {
        switch self {
        case .pen, .monoline, .fountainPen: return [1.5, 3, 5, 8, 12]
        case .pencil: return [1, 2, 3, 5, 8]
        case .marker, .crayon, .watercolor: return [6, 10, 16, 24, 34]
        case .highlighter: return [10, 16, 22, 30, 40]
        }
    }
}

/// Which lines a table draws.
enum TableBorders: String, Codable, CaseIterable {
    case all, none, outside, inside, horizontal, vertical

    var title: String {
        switch self {
        case .all: return "All Borders"
        case .none: return "No Borders"
        case .outside: return "Outside Only"
        case .inside: return "Inside Only"
        case .horizontal: return "Horizontal Lines"
        case .vertical: return "Vertical Lines"
        }
    }
}

struct DrawingData: Codable, Equatable {
    /// Size of the item when the strokes were captured. Strokes scale with the frame.
    var baseSize: CGSize
    var strokes: [InkStroke]
}

// MARK: - Tables

struct TableData: Codable, Equatable {
    var rows: Int
    var columns: Int
    /// Cell text by row, then column.
    var cells: [[String]]
    /// The first row is drawn as a header.
    var hasHeader: Bool
    /// Which lines are drawn. Nil means all.
    var borders: TableBorders? = nil

    init(rows: Int, columns: Int, hasHeader: Bool = true) {
        self.rows = rows
        self.columns = columns
        self.hasHeader = hasHeader
        self.cells = Array(repeating: Array(repeating: "", count: columns), count: rows)
    }

    func text(_ row: Int, _ column: Int) -> String {
        guard cells.indices.contains(row), cells[row].indices.contains(column) else { return "" }
        return cells[row][column]
    }

    mutating func setText(_ text: String, _ row: Int, _ column: Int) {
        normalize()
        guard cells.indices.contains(row), cells[row].indices.contains(column) else { return }
        cells[row][column] = text
    }

    /// Makes `cells` match `rows` and `columns`, which files from other apps may not.
    mutating func normalize() {
        rows = max(1, rows)
        columns = max(1, columns)
        if cells.count > rows { cells.removeLast(cells.count - rows) }
        while cells.count < rows { cells.append([]) }
        for r in cells.indices {
            if cells[r].count > columns { cells[r].removeLast(cells[r].count - columns) }
            while cells[r].count < columns { cells[r].append("") }
        }
    }
}

// MARK: - Board item

/// One object on a board. The fields that matter depend on `kind`.
struct BoardItem: Identifiable, Equatable {
    var id = UUID()
    var kind: ItemKind
    /// Unrotated frame in board coordinates. Rotation turns it around its center.
    var frame: CGRect
    var rotation: CGFloat = 0
    var groupID: UUID? = nil
    var locked = false
    var opacity: CGFloat = 1

    var text: String = ""
    var textStyle = TextStyle()

    var shape: ShapeKind? = nil
    var fill: RGBA? = nil
    var stroke: RGBA? = nil
    var strokeWidth: CGFloat = 2
    var dashed = false
    /// Round dots instead of a solid or dashed line. Wins over `dashed`.
    var dotted = false
    /// A soft drop shadow under the item.
    var shadow = false
    /// For rounded rectangles: corner radius as a fraction (0...1) of half the shorter side.
    var cornerRadius: CGFloat? = nil
    /// For speech bubbles: where the tail points, in fractions of the frame (can be outside 0...1).
    var tail: CGPoint? = nil

    var imageData: Data? = nil
    /// The PDF for PDF items, or the attached file's bytes for file items.
    var pdfData: Data? = nil
    /// Original name of an attached file.
    var fileName: String? = nil
    /// A web address. Cards with a link open it on double-click.
    var link: String? = nil
    var drawing: DrawingData? = nil
    var connector: ConnectorData? = nil
    var table: TableData? = nil
    /// In a board file, the path inside the archive of this item's image or PDF.
    var mediaFile: String? = nil
    /// Set for shapes from the shape library. `shape` then holds a fallback for older readers.
    var libraryShape: LibraryShape? = nil
    /// For images: the shape the picture is cut to (Mask with Shape). Nil shows the whole rectangle.
    var maskShape: ShapeKind? = nil
    /// Whether resizing keeps the proportions. Nil uses the kind's usual behavior.
    var keepProportions: Bool? = nil
    /// For stars: the number of points. For pentagons, hexagons and octagons: the number of sides.
    var points: Int? = nil
    /// For shapes drawn with the pen or made editable: the outline, point by point. Wins over
    /// `libraryShape` and `shape`.
    var outline: ShapeOutline? = nil
    /// For link cards: the page title from the link preview.
    var linkTitle: String? = nil
    /// For images: the part of the picture shown, in fractions of the whole picture. Nil shows all of it.
    var imageCrop: CGRect? = nil
    /// For sticky notes and shapes: whether text shrinks to fit. Nil means yes. Off keeps the font size.
    var autosizeText: Bool? = nil
    /// For sticky notes and shapes: where the text sits, "top", "middle" or "bottom". Nil means middle.
    var textVertical: String? = nil
    /// For 3D models: how far the model is turned, in radians (x turns left and right, y tips it).
    var modelAngles: CGPoint? = nil

    init(kind: ItemKind, frame: CGRect) {
        self.kind = kind
        self.frame = frame
    }

    /// Items with one block of editable text.
    var hasText: Bool { kind == .sticky || kind == .text || kind == .shape || kind == .card }

    /// Items whose text style can be changed (tables style all their cells).
    var usesTextStyle: Bool { hasText || kind == .table }

    /// Text boxes and cards grow and shrink with their text.
    var autoHeight: Bool {
        if kind == .card && link != nil && (linkTitle != nil || imageData != nil) { return false }
        return kind == .text || kind == .card
    }

    /// Items that resize from the corners and keep their proportions.
    var keepsAspectRatio: Bool { keepProportions ?? (kind == .sticky || kind == .image || kind == .pdf) }

    /// Shapes whose number of points or sides can be changed.
    var hasAdjustablePoints: Bool {
        guard kind == .shape, libraryShape == nil, outline == nil, let shape else { return false }
        return shape == .star || shape == .pentagon || shape == .hexagon || shape == .octagon
    }

    var isConnector: Bool { kind == .connector }

    var center: CGPoint { frame.center }
}

extension BoardItem: Codable {
    enum CodingKeys: String, CodingKey {
        case id, kind, frame, rotation, groupID, locked, opacity, text, textStyle
        case shape, fill, stroke, strokeWidth, dashed, imageData, pdfData, drawing, connector, table, mediaFile
        case fileName, link, libraryShape, dotted, shadow, cornerRadius, tail
        case maskShape, keepProportions, points, outline, linkTitle, modelAngles, autosizeText, textVertical, imageCrop
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(ItemKind.self, forKey: .kind)
        frame = try c.decode(CGRect.self, forKey: .frame)
        id = c.value(.id, default: UUID())
        rotation = c.value(.rotation, default: 0)
        groupID = c.optionalValue(.groupID)
        locked = c.value(.locked, default: false)
        opacity = c.value(.opacity, default: 1)
        text = c.value(.text, default: "")
        textStyle = c.value(.textStyle, default: TextStyle())
        shape = c.optionalValue(.shape)
        fill = c.optionalValue(.fill)
        stroke = c.optionalValue(.stroke)
        strokeWidth = c.value(.strokeWidth, default: 2)
        dashed = c.value(.dashed, default: false)
        imageData = c.optionalValue(.imageData)
        pdfData = c.optionalValue(.pdfData)
        drawing = c.optionalValue(.drawing)
        connector = c.optionalValue(.connector)
        table = c.optionalValue(.table)
        mediaFile = c.optionalValue(.mediaFile)
        fileName = c.optionalValue(.fileName)
        link = c.optionalValue(.link)
        libraryShape = c.optionalValue(.libraryShape)
        dotted = c.value(.dotted, default: false)
        shadow = c.value(.shadow, default: false)
        cornerRadius = c.optionalValue(.cornerRadius)
        tail = c.optionalValue(.tail)
        maskShape = c.optionalValue(.maskShape)
        keepProportions = c.optionalValue(.keepProportions)
        points = c.optionalValue(.points)
        outline = c.optionalValue(.outline)
        linkTitle = c.optionalValue(.linkTitle)
        modelAngles = c.optionalValue(.modelAngles)
        autosizeText = c.optionalValue(.autosizeText)
        textVertical = c.optionalValue(.textVertical)
        imageCrop = c.optionalValue(.imageCrop)
        table?.normalize()
    }
}

// MARK: - Factories

extension BoardItem {
    static let stickySize: CGFloat = 200
    /// Corner rounding of new photos, as a fraction of half the shorter side.
    static let photoCornerFraction: CGFloat = 0.07

    static func sticky(center: CGPoint, color: RGBA) -> BoardItem {
        var item = BoardItem(kind: .sticky,
                             frame: CGRect(center: center, size: CGSize(width: stickySize, height: stickySize)))
        item.fill = color
        item.textStyle.fontSize = 26
        item.textStyle.alignment = .center
        return item
    }

    static func textBox(center: CGPoint) -> BoardItem {
        var item = BoardItem(kind: .text, frame: CGRect(center: center, size: CGSize(width: 240, height: 34)))
        item.textStyle.fontSize = 22
        item.textStyle.alignment = .left
        return item
    }

    static func shape(_ kind: ShapeKind, center: CGPoint) -> BoardItem {
        var item = BoardItem(kind: .shape, frame: CGRect(center: center, size: kind.defaultSize))
        item.shape = kind
        item.fill = Palette.defaultShapeFill
        item.stroke = nil
        item.strokeWidth = 2
        item.textStyle.fontSize = 18
        if kind == .speechBubble {
            item.tail = CGPoint(x: 0.12, y: 1.15)
        }
        return item
    }

    static func libraryShape(_ shape: LibraryShape, center: CGPoint) -> BoardItem {
        var item = BoardItem.shape(.rectangle, center: center)
        item.frame = CGRect(center: center, size: ShapeLibrary.naturalSize(for: shape))
        item.libraryShape = shape
        return item
    }

    static func card(center: CGPoint) -> BoardItem {
        var item = BoardItem(kind: .card, frame: CGRect(center: center, size: CGSize(width: 260, height: 90)))
        item.fill = Palette.white
        item.textStyle.fontSize = 17
        item.textStyle.alignment = .left
        return item
    }

    static func table(center: CGPoint, rows: Int = 2, columns: Int = 2) -> BoardItem {
        let size = CGSize(width: CGFloat(columns) * 160, height: CGFloat(rows) * 80)
        var item = BoardItem(kind: .table, frame: CGRect(center: center, size: size))
        item.table = TableData(rows: rows, columns: columns, hasHeader: false)
        item.fill = Palette.white
        item.stroke = RGBA(hex: 0xB8B8BD)
        item.strokeWidth = 1
        item.textStyle.fontSize = 15
        item.textStyle.alignment = .left
        return item
    }

    static func connector(from start: ConnectorEnd, to end: ConnectorEnd,
                          style: ConnectorStyle, endHead: ArrowHead) -> BoardItem {
        let rect = CGRect.spanning(start.point, end.point)
        var item = BoardItem(kind: .connector, frame: rect)
        item.connector = ConnectorData(start: start, end: end, style: style, startHead: .none, endHead: endHead)
        item.stroke = Palette.defaultLine
        item.strokeWidth = 2
        item.textStyle.fontSize = 14
        item.textStyle.alignment = .center
        return item
    }
}

// MARK: - Lenient decoding helpers

extension KeyedDecodingContainer {
    /// Decodes a value, falling back to `defaultValue` when the key is missing
    /// or holds something unexpected. Keeps older and newer board files readable.
    func value<T: Decodable>(_ key: Key, default defaultValue: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? defaultValue
    }

    func optionalValue<T: Decodable>(_ key: Key) -> T? {
        try? decodeIfPresent(T.self, forKey: key)
    }
}
