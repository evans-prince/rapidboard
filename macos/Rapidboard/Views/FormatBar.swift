import AppKit
import SwiftUI

/// The small bar that floats just above the selection, like a freeform canvas app's:
/// a color dot, an outline button and Aa for text, plus a menu with the rest.
/// While typing it shows text controls under the item instead.
struct FormatBar: View {
    @ObservedObject var editor: BoardEditor
    /// True while text is being typed in the selected item.
    var editingText: Bool

    @State private var showSticky = false
    @State private var showFill = false
    @State private var showOutline = false
    @State private var showText = false
    @State private var showTable = false
    @State private var showBorders = false

    private var items: [BoardItem] { editor.selectedItems.filter { !$0.locked && !$0.isConnector } }
    private func has(_ test: (BoardItem) -> Bool) -> Bool { items.contains(where: test) }

    static let fillable: (BoardItem) -> Bool = {
        $0.kind == .shape || $0.kind == .text || $0.kind == .card
    }
    static let outlinable: (BoardItem) -> Bool = {
        $0.kind == .shape || $0.kind == .text || $0.kind == .image || $0.kind == .card
    }

    var body: some View {
        HStack(spacing: 2) {
            if editingText {
                TextEditingControls(editor: editor)
            } else {
                if has({ $0.kind == .sticky }) {
                    barButton(help: "Sticky note color", active: showSticky) { showSticky.toggle() } label: {
                        ColorDot(color: items.first(where: { $0.kind == .sticky })?.fill ?? Palette.stickyColors[0])
                    }
                    .popover(isPresented: $showSticky, arrowEdge: .top) { stickyPopover }
                }
                if has(Self.fillable) {
                    barButton(help: "Fill", active: showFill) { showFill.toggle() } label: {
                        ColorDot(color: items.first(where: Self.fillable)?.fill)
                    }
                    .popover(isPresented: $showFill, arrowEdge: .top) { fillPopover }
                }
                if has(Self.outlinable) {
                    barButton(help: "Outline", active: showOutline) { showOutline.toggle() } label: {
                        OutlineIcon(hasOutline: items.first(where: Self.outlinable)?.stroke != nil)
                    }
                    .popover(isPresented: $showOutline, arrowEdge: .top) { OutlinePopover(editor: editor) }
                }
                if has({ $0.kind == .table }) {
                    barButton(help: "Rows and columns", active: showTable) { showTable.toggle() } label: {
                        Image(systemName: "tablecells")
                    }
                    .popover(isPresented: $showTable, arrowEdge: .top) { TableSizePopover(editor: editor) }
                    barButton(help: "Borders and fill", active: showBorders) { showBorders.toggle() } label: {
                        Image(systemName: "square.dashed.inset.filled")
                    }
                    .popover(isPresented: $showBorders, arrowEdge: .top) { TableBordersPopover(editor: editor) }
                }
                if has({ $0.kind == .drawing }) {
                    InkColorButton(editor: editor)
                }
                if has(\.usesTextStyle) {
                    barButton(help: "Text", active: showText) { showText.toggle() } label: {
                        Text("Aa").font(.system(size: 13, weight: .medium))
                    }
                    .popover(isPresented: $showText, arrowEdge: .top) { TextPopover(editor: editor) }
                }
                MoreMenu(editor: editor)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.14)))
        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        .fixedSize()
    }

    private func barButton<Content: View>(help: String, active: Bool, action: @escaping () -> Void,
                                          @ViewBuilder label: () -> Content) -> some View {
        Button(action: action) {
            label()
                .frame(width: 28, height: 24)
                .background(active ? Color.primary.opacity(0.12) : Color.clear, in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: Sticky notes

    private var stickyPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ForEach(Array(Palette.stickyColors.enumerated()), id: \.offset) { pair in
                    SwatchButton(color: pair.element,
                                 selected: items.first(where: { $0.kind == .sticky })?.fill == pair.element,
                                 size: 26) {
                        editor.modifySelected("Change Color") { item in
                            if item.kind == .sticky { item.fill = pair.element }
                        }
                    }
                }
            }
            Picker("Size", selection: Binding(
                get: { items.first(where: { $0.kind == .sticky })?.frame.width.rounded() ?? 200 },
                set: { (size: CGFloat) in
                    editor.modifySelected("Change Size") { item in
                        guard item.kind == .sticky else { return }
                        item.frame = CGRect(center: item.frame.center, size: CGSize(width: size, height: size))
                    }
                })) {
                Text("Small").tag(CGFloat(140))
                Text("Medium").tag(CGFloat(200))
                Text("Large").tag(CGFloat(280))
            }
            .pickerStyle(.segmented)
        }
        .padding(12)
    }

    // MARK: Fill

    private var fillPopover: some View {
        let current: RGBA? = items.first(where: Self.fillable)?.fill
        return VStack(spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 10), count: 6), spacing: 10) {
                ForEach(Palette.fillColors, id: \.self) { color in
                    SwatchButton(color: color, selected: current == color, size: 26) { setFill(color) }
                }
            }
            HStack(spacing: 10) {
                Button("No Fill") { setFill(nil) }
                    .frame(maxWidth: .infinity)
                ColorPicker("", selection: Binding(
                    get: { (current ?? Palette.defaultShapeFill).color },
                    set: { setFill(RGBA(color: $0), coalesce: true) }), supportsOpacity: true)
                    .labelsHidden()
                    .help("Choose any color")
            }
        }
        .padding(12)
        .frame(width: 236)
    }

    private func setFill(_ color: RGBA?, coalesce: Bool = false) {
        editor.modifySelected("Change Fill", coalesceKey: coalesce ? "fill" : nil) { item in
            if Self.fillable(item) { item.fill = color }
        }
    }
}

// MARK: - Shared pieces

struct ColorDot: View {
    var color: RGBA?

    var body: some View {
        ZStack {
            if let color {
                Circle().fill(color.color)
            } else {
                Circle().fill(Color.white)
                Path { path in
                    path.move(to: CGPoint(x: 3, y: 13))
                    path.addLine(to: CGPoint(x: 13, y: 3))
                }
                .stroke(Color.red, lineWidth: 1.5)
            }
            Circle().stroke(Color.primary.opacity(0.25), lineWidth: 1)
        }
        .frame(width: 16, height: 16)
    }
}

/// A pencil, crossed out in red when the item has no outline.
struct OutlineIcon: View {
    var hasOutline: Bool

    var body: some View {
        ZStack {
            Image(systemName: "pencil.line")
            if !hasOutline {
                Path { path in
                    path.move(to: CGPoint(x: 2, y: 14))
                    path.addLine(to: CGPoint(x: 14, y: 2))
                }
                .stroke(Color.red, lineWidth: 1.5)
                .frame(width: 16, height: 16)
            }
        }
    }
}

struct SwatchButton: View {
    var color: RGBA
    var selected: Bool
    var size: CGFloat = 22
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(color.color)
                Circle().stroke(Color.primary.opacity(0.2), lineWidth: 1)
                if selected {
                    Circle().stroke(Color.white, lineWidth: 2.5).padding(5)
                }
            }
            .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
    }
}

/// A row of color swatches with a button for any color.
struct ColorChooser: View {
    var current: RGBA?
    var colors: [RGBA] = Palette.fillColors
    var onPick: (RGBA, Bool) -> Void

    var body: some View {
        HStack(spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(20), spacing: 7), count: 6), spacing: 7) {
                ForEach(colors, id: \.self) { color in
                    SwatchButton(color: color, selected: current == color, size: 20) { onPick(color, false) }
                }
            }
            ColorPicker("", selection: Binding(
                get: { (current ?? Palette.black).color },
                set: { onPick(RGBA(color: $0), true) }), supportsOpacity: true)
                .labelsHidden()
        }
    }
}

/// Solid, dashed or dotted, or no line at all.
enum LinePattern: String, CaseIterable, Identifiable {
    case noLine, solid, dashed, dotted

    var id: String { rawValue }

    static func of(_ item: BoardItem) -> LinePattern {
        if item.stroke == nil { return .noLine }
        if item.dotted { return .dotted }
        return item.dashed ? .dashed : .solid
    }

    func apply(to item: inout BoardItem, defaultColor: RGBA) {
        switch self {
        case .noLine:
            item.stroke = nil
        case .solid, .dashed, .dotted:
            if item.stroke == nil { item.stroke = defaultColor }
            item.dashed = self == .dashed
            item.dotted = self == .dotted
        }
    }

    var symbolName: String {
        switch self {
        case .noLine: return "nosign"
        case .solid: return "line.diagonal"
        case .dashed: return "line.3.horizontal"
        case .dotted: return "ellipsis"
        }
    }

    var title: String {
        switch self {
        case .noLine: return "None"
        case .solid: return "Solid"
        case .dashed: return "Dashed"
        case .dotted: return "Dotted"
        }
    }
}

// MARK: - Outline

struct OutlinePopover: View {
    @ObservedObject var editor: BoardEditor

    private var item: BoardItem? { editor.selectedItems.first(where: FormatBar.outlinable) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Outline", selection: Binding(
                get: { item.map(LinePattern.of) ?? .noLine },
                set: { (pattern: LinePattern) in
                    editor.modifySelected("Change Outline") { item in
                        if FormatBar.outlinable(item) { pattern.apply(to: &item, defaultColor: Palette.black) }
                    }
                })) {
                ForEach(LinePattern.allCases) { pattern in
                    Image(systemName: pattern.symbolName).help(pattern.title).tag(pattern)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if item?.stroke != nil {
                Stepper(value: Binding(
                    get: { item?.strokeWidth ?? 2 },
                    set: { (width: CGFloat) in
                        editor.modifySelected("Change Width", coalesceKey: "outlineWidth") { item in
                            if FormatBar.outlinable(item) { item.strokeWidth = width }
                        }
                    }), in: 1...30, step: 1) {
                    Label("\(Int(item?.strokeWidth ?? 2)) pt", systemImage: "line.3.horizontal")
                }
                ColorChooser(current: item?.stroke, colors: Palette.fillColors) { color, coalesce in
                    editor.modifySelected("Change Outline Color", coalesceKey: coalesce ? "outlineColor" : nil) { item in
                        if FormatBar.outlinable(item) { item.stroke = color }
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 250)
    }
}

// MARK: - Text

/// The text styles offered at the top of the text options.
enum TextPreset: String, CaseIterable, Identifiable {
    case title, heading, subheading, body, small

    var id: String { rawValue }

    var title: String {
        switch self {
        case .title: return "Title"
        case .heading: return "Heading"
        case .subheading: return "Subheading"
        case .body: return "Body"
        case .small: return "Small"
        }
    }

    var size: CGFloat {
        switch self {
        case .title: return 40
        case .heading: return 30
        case .subheading: return 24
        case .body: return 18
        case .small: return 14
        }
    }

    var bold: Bool { self == .title || self == .heading || self == .subheading }

    static func matching(_ style: TextStyle) -> TextPreset? {
        allCases.first { $0.size == style.fontSize && $0.bold == style.bold }
    }
}

struct TextPopover: View {
    @ObservedObject var editor: BoardEditor

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                PresetMenu(editor: editor)
                    .frame(width: 120)
                StyleToggles(editor: editor)
            }
            HStack(spacing: 8) {
                SizeStepper(editor: editor)
                    .frame(width: 120, alignment: .leading)
                AlignmentPicker(editor: editor)
            }
            HStack(spacing: 8) {
                FontMenu(editor: editor)
                    .frame(width: 120)
                ColorChooser(current: TextBindings(editor: editor).style.color, colors: Palette.textColors) { color, coalesce in
                    TextBindings(editor: editor).set(\.color, color, name: "Change Text Color", coalesce: coalesce)
                }
            }
        }
        .padding(12)
    }
}

/// The text controls shown under an item while typing in it.
struct TextEditingControls: View {
    @ObservedObject var editor: BoardEditor
    @State private var showColor = false

    var body: some View {
        HStack(spacing: 6) {
            PresetMenu(editor: editor)
                .frame(width: 100)
            Divider().frame(height: 16)
            StyleToggles(editor: editor, compact: true)
            AlignmentPicker(editor: editor)
            SizeStepper(editor: editor)
            Button {
                showColor.toggle()
            } label: {
                ColorDot(color: TextBindings(editor: editor).style.color)
            }
            .buttonStyle(.plain)
            .help("Text color")
            .popover(isPresented: $showColor, arrowEdge: .bottom) {
                ColorChooser(current: TextBindings(editor: editor).style.color, colors: Palette.textColors) { color, coalesce in
                    TextBindings(editor: editor).set(\.color, color, name: "Change Text Color", coalesce: coalesce)
                }
                .padding(12)
            }
        }
        .controlSize(.small)
    }
}

/// Reads the text style of the selection and writes to every item with text.
struct TextBindings {
    let editor: BoardEditor

    var style: TextStyle {
        editor.selectedItems.first(where: { $0.usesTextStyle || $0.isConnector })?.textStyle ?? TextStyle()
    }

    func set<T>(_ keyPath: WritableKeyPath<TextStyle, T>, _ value: T, name: String, coalesce: Bool = false) {
        editor.modifySelected(name, coalesceKey: coalesce ? name : nil) { item in
            if item.usesTextStyle || item.isConnector { item.textStyle[keyPath: keyPath] = value }
        }
        editor.canvas?.textStyleDidChange()
    }

    func binding<T>(_ keyPath: WritableKeyPath<TextStyle, T>, name: String) -> Binding<T> {
        Binding(get: { style[keyPath: keyPath] }, set: { set(keyPath, $0, name: name) })
    }
}

struct PresetMenu: View {
    @ObservedObject var editor: BoardEditor

    var body: some View {
        let bindings = TextBindings(editor: editor)
        Menu {
            ForEach(TextPreset.allCases) { preset in
                Button(preset.title) {
                    editor.modifySelected("Change Text Style") { item in
                        guard item.usesTextStyle || item.isConnector else { return }
                        item.textStyle.fontSize = preset.size
                        item.textStyle.bold = preset.bold
                    }
                    editor.canvas?.textStyleDidChange()
                }
            }
        } label: {
            Text(TextPreset.matching(bindings.style)?.title ?? "Custom")
                .frame(maxWidth: .infinity)
        }
        .menuIndicator(.hidden)
        .help("Text style")
    }
}

struct StyleToggles: View {
    @ObservedObject var editor: BoardEditor
    var compact = false

    var body: some View {
        let bindings = TextBindings(editor: editor)
        HStack(spacing: 2) {
            Toggle(isOn: bindings.binding(\.bold, name: "Bold")) { Image(systemName: "bold") }
                .toggleStyle(.button)
                .help("Bold")
            if !compact {
                Toggle(isOn: bindings.binding(\.italic, name: "Italic")) { Image(systemName: "italic") }
                    .toggleStyle(.button)
                    .help("Italic")
                Toggle(isOn: bindings.binding(\.underline, name: "Underline")) { Image(systemName: "underline") }
                    .toggleStyle(.button)
                    .help("Underline")
                Toggle(isOn: bindings.binding(\.strikethrough, name: "Strikethrough")) { Image(systemName: "strikethrough") }
                    .toggleStyle(.button)
                    .help("Strikethrough")
            }
        }
    }
}

struct SizeStepper: View {
    @ObservedObject var editor: BoardEditor

    var body: some View {
        let bindings = TextBindings(editor: editor)
        Stepper(value: Binding(
            get: { bindings.style.fontSize },
            set: { (size: CGFloat) in bindings.set(\.fontSize, size, name: "Change Size", coalesce: true) }),
                in: 8...200, step: 1) {
            Text("\(Int(bindings.style.fontSize)) pt")
                .monospacedDigit()
        }
        .help("Text size")
    }
}

struct AlignmentPicker: View {
    @ObservedObject var editor: BoardEditor

    var body: some View {
        Picker("Alignment", selection: TextBindings(editor: editor).binding(\.alignment, name: "Change Alignment")) {
            Image(systemName: "text.alignleft").tag(TextAlignmentOption.left)
            Image(systemName: "text.aligncenter").tag(TextAlignmentOption.center)
            Image(systemName: "text.alignright").tag(TextAlignmentOption.right)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}

struct FontMenu: View {
    @ObservedObject var editor: BoardEditor

    var body: some View {
        let bindings = TextBindings(editor: editor)
        Menu {
            Button("System") { bindings.set(\.fontFamily, nil, name: "Change Font") }
            Divider()
            ForEach(TextLayout.availableFamilies, id: \.self) { family in
                Button(family) { bindings.set(\.fontFamily, family, name: "Change Font") }
            }
        } label: {
            Text(bindings.style.fontFamily ?? "System")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .help("Font")
    }
}

// MARK: - Tables

struct TableSizePopover: View {
    @ObservedObject var editor: BoardEditor

    private var table: TableData? {
        editor.selectedItems.first(where: { $0.kind == .table }).map(TableLayout.data(of:))
    }

    var body: some View {
        Form {
            Stepper(value: Binding(get: { table?.rows ?? 2 }, set: { resize(rows: $0, columns: nil) }), in: 1...50) {
                HStack {
                    Text("Rows")
                    Spacer()
                    Text("\(table?.rows ?? 2)").monospacedDigit()
                }
            }
            Stepper(value: Binding(get: { table?.columns ?? 2 }, set: { resize(rows: nil, columns: $0) }), in: 1...20) {
                HStack {
                    Text("Columns")
                    Spacer()
                    Text("\(table?.columns ?? 2)").monospacedDigit()
                }
            }
            Toggle("Header Row", isOn: Binding(
                get: { table?.hasHeader ?? false },
                set: { value in editor.modifySelected("Header Row") { item in item.table?.hasHeader = value } }))
        }
        .padding(12)
        .frame(width: 220)
    }

    /// Changes the number of rows or columns, growing or shrinking the table to match.
    private func resize(rows: Int?, columns: Int?) {
        editor.canvas?.endTextEditing()
        editor.modifySelected(rows != nil ? "Change Rows" : "Change Columns") { item in
            guard item.kind == .table else { return }
            var data = TableLayout.data(of: item)
            let rowHeight: CGFloat = item.frame.height / CGFloat(data.rows)
            let columnWidth: CGFloat = item.frame.width / CGFloat(data.columns)
            let newRows: Int = max(1, rows ?? data.rows)
            let newColumns: Int = max(1, columns ?? data.columns)
            guard newRows != data.rows || newColumns != data.columns else { return }
            item.frame.size.height = rowHeight * CGFloat(newRows)
            item.frame.size.width = columnWidth * CGFloat(newColumns)
            data.rows = newRows
            data.columns = newColumns
            data.normalize()
            item.table = data
        }
    }
}

struct TableBordersPopover: View {
    @ObservedObject var editor: BoardEditor

    private var item: BoardItem? { editor.selectedItems.first(where: { $0.kind == .table }) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Table Borders").font(.headline)
            Picker("Borders", selection: Binding(
                get: { item?.table?.borders ?? .all },
                set: { (value: TableBorders) in
                    editor.modifySelected("Change Borders") { item in item.table?.borders = value }
                })) {
                ForEach(TableBorders.allCases, id: \.self) { borders in
                    Image(systemName: Self.symbol(for: borders)).help(borders.title).tag(borders)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Stepper(value: Binding(
                get: { item?.strokeWidth ?? 1 },
                set: { (width: CGFloat) in
                    editor.modifySelected("Change Width", coalesceKey: "tableBorder") { item in
                        if item.kind == .table { item.strokeWidth = width }
                    }
                }), in: 0.5...8, step: 0.5) {
                Text(String(format: "%.1f pt", Double(item?.strokeWidth ?? 1)))
                    .monospacedDigit()
            }
            ColorChooser(current: item?.stroke, colors: Palette.fillColors) { color, coalesce in
                editor.modifySelected("Change Border Color", coalesceKey: coalesce ? "tableBorderColor" : nil) { item in
                    if item.kind == .table { item.stroke = color }
                }
            }
            Divider()
            Text("Table Fill").font(.headline)
            ColorChooser(current: item?.fill, colors: Palette.fillColors) { color, coalesce in
                editor.modifySelected("Change Table Fill", coalesceKey: coalesce ? "tableFill" : nil) { item in
                    if item.kind == .table { item.fill = color }
                }
            }
        }
        .padding(12)
        .frame(width: 260)
    }

    static func symbol(for borders: TableBorders) -> String {
        switch borders {
        case .all: return "tablecells"
        case .none: return "nosign"
        case .outside: return "square"
        case .inside: return "plus"
        case .horizontal: return "line.3.horizontal"
        case .vertical: return "rectangle.split.3x1"
        }
    }
}

// MARK: - Drawings

struct InkColorButton: View {
    @ObservedObject var editor: BoardEditor
    @State private var showing = false

    private var color: RGBA? {
        editor.selectedItems.first(where: { $0.kind == .drawing })?.drawing?.strokes.first?.color
    }

    var body: some View {
        Button {
            showing.toggle()
        } label: {
            ColorDot(color: color)
                .frame(width: 28, height: 24)
        }
        .buttonStyle(.plain)
        .help("Ink color")
        .popover(isPresented: $showing, arrowEdge: .top) {
            ColorChooser(current: color, colors: Palette.textColors) { value, coalesce in
                editor.modifySelected("Change Ink", coalesceKey: coalesce ? "ink" : nil) { item in
                    guard item.kind == .drawing, var drawing = item.drawing else { return }
                    for i in drawing.strokes.indices {
                        drawing.strokes[i].color = value
                    }
                    item.drawing = drawing
                }
            }
            .padding(12)
        }
    }
}

// MARK: - More

/// Everything else: shape, shadow, opacity, arrange, lock, style and delete.
struct MoreMenu: View {
    @ObservedObject var editor: BoardEditor

    var body: some View {
        Menu {
            if editor.selectedItems.contains(where: { $0.kind == .shape }) {
                Menu("Shape") {
                    ForEach(ShapeKind.allCases) { kind in
                        Button {
                            editor.modifySelected("Change Shape") { item in
                                if item.kind == .shape {
                                    item.shape = kind
                                    item.libraryShape = nil
                                    item.points = nil
                                }
                            }
                        } label: {
                            Label(kind.title, systemImage: kind.symbolName)
                        }
                    }
                }
            }
            if let count = editor.selectedPointCount {
                let isStar: Bool = editor.selectedItems.contains { $0.shape == .star }
                let pointsTitle: String = (isStar ? "Points" : "Sides") + " (\(count))"
                Menu(pointsTitle) {
                    ForEach(Array(3...12), id: \.self) { n in
                        Button("\(n)") { editor.setPointCount(n) }
                    }
                }
            }
            if editor.canCombineShapes {
                Menu("Combine Shapes") {
                    ForEach(ShapeOperation.allCases) { operation in
                        Button(operation.title) { editor.combineShapes(operation) }
                    }
                }
            }
            if editor.canBreakApart {
                Button("Break Apart") { editor.breakApart() }
            }
            if editor.canMakeEditable {
                Button(editor.selectedItems.first?.outline == nil ? "Make Editable" : "Edit Points") {
                    editor.makeEditable()
                }
            }
            if editor.selectionHasImage {
                Menu("Mask with Shape") {
                    Button("No Mask") { editor.setMaskShape(nil) }
                    Divider()
                    ForEach(BoardEditor.maskShapes) { kind in
                        Button(kind.title) { editor.setMaskShape(kind) }
                    }
                }
                Button("Remove Background") { editor.removeBackgroundFromSelection() }
                Toggle("Rounded Corners", isOn: Binding(
                    get: { editor.selectionHasRoundedImage },
                    set: { _ in editor.toggleImageCorners() }))
                Button("Crop…") { editor.cropSelectedImage() }
                Button("Original Size") { editor.originalImageSize() }
                Button("Replace Image…") { editor.replaceImageWithPanel() }
            }
            if editor.canAutosizeText {
                Toggle("Autosize Text", isOn: Binding(
                    get: { editor.selectionAutosizesText },
                    set: { _ in editor.toggleAutosizeText() }))
                Picker("Text Position", selection: Binding(
                    get: { editor.selectedTextVertical },
                    set: { editor.setTextVertical($0) })) {
                    Text("Top").tag("top")
                    Text("Middle").tag("middle")
                    Text("Bottom").tag("bottom")
                }
            }
            if editor.selectionHasLine {
                Button("Toggle Line Type") { editor.toggleLineType() }
            }
            Toggle("Shadow", isOn: Binding(
                get: { !editor.selectedItems.isEmpty && editor.selectedItems.allSatisfy(\.shadow) },
                set: { _ in editor.toggleShadow() }))
            Toggle("Constrain Proportions", isOn: Binding(
                get: { editor.selectionConstrainsProportions },
                set: { _ in editor.toggleConstrainProportions() }))
            Menu("Opacity") {
                ForEach([100, 75, 50, 25], id: \.self) { percent in
                    Button("\(percent)%") {
                        editor.modifySelected("Change Opacity") { $0.opacity = CGFloat(percent) / 100 }
                    }
                }
            }
            Divider()
            Button("Copy Style") { editor.copyStyle() }
                .disabled(!editor.canCopyStyle)
            Button("Paste Style") { editor.pasteStyle() }
                .disabled(!editor.canPasteStyle)
            if editor.canSaveInsertStyle {
                Button("Save Style for New Items") { editor.saveInsertStyle() }
            }
            Divider()
            Button("Bring to Front") { editor.bringToFront() }
            Button("Bring Forward") { editor.bringForward() }
            Button("Send Backward") { editor.sendBackward() }
            Button("Send to Back") { editor.sendToBack() }
            Divider()
            Button("Group") { editor.groupSelection() }
                .disabled(!editor.canGroup)
            Button("Ungroup") { editor.ungroupSelection() }
                .disabled(!editor.canUngroup)
            Button(editor.selectionIsLocked ? "Unlock" : "Lock") { editor.toggleLock() }
            Button("Duplicate") { editor.duplicateSelection() }
            Divider()
            Button("Delete", role: .destructive) { editor.deleteSelection() }
        } label: {
            Image(systemName: "ellipsis")
                .frame(width: 24, height: 24)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
    }
}
