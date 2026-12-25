import AppKit

/// Something Quick Insert can add.
enum QuickInsertAction: Equatable {
    case sticky, text, card, table, media, square
    case shape(ShapeKind)
    case tool(Tool)
    /// A shape from the shape library, by name.
    case library(String)
    case curve
    case openLibrary
    case openImageLibrary
    case photos
    /// A picture from the image library, by its file.
    case sticker(String)
}

struct QuickInsertCommand: Equatable {
    /// What you type and what the list shows, in lowercase.
    var name: String
    var action: QuickInsertAction

    var symbolName: String {
        switch action {
        case .sticky: return "note"
        case .text: return "character.textbox"
        case .card: return "doc.text"
        case .table: return "tablecells"
        case .media: return "paperclip"
        case .square: return "square"
        case .shape(let kind): return kind.symbolName
        case .tool(let tool): return tool.symbolName
        case .library: return "square.on.circle"
        case .curve: return "point.topleft.down.curvedto.point.bottomright.up"
        case .openLibrary: return "books.vertical"
        case .openImageLibrary: return "face.smiling"
        case .photos: return "photo.on.rectangle"
        case .sticker: return "face.smiling"
        }
    }

    /// Every name Quick Insert knows, including friendly alternatives such as "circle" for an oval.
    static let all: [QuickInsertCommand] = {
        var list: [QuickInsertCommand] = [
            QuickInsertCommand(name: "sticky note", action: .sticky),
            QuickInsertCommand(name: "note", action: .sticky),
            QuickInsertCommand(name: "text", action: .text),
            QuickInsertCommand(name: "label", action: .text),
            QuickInsertCommand(name: "card", action: .card),
            QuickInsertCommand(name: "table", action: .table),
            QuickInsertCommand(name: "grid table", action: .table),
            QuickInsertCommand(name: "circle", action: .shape(.oval)),
            QuickInsertCommand(name: "ellipse", action: .shape(.oval)),
            QuickInsertCommand(name: "square", action: .square),
            QuickInsertCommand(name: "box", action: .shape(.rectangle)),
            QuickInsertCommand(name: "bubble", action: .shape(.speechBubble)),
            QuickInsertCommand(name: "callout", action: .shape(.speechBubble)),
            QuickInsertCommand(name: "line", action: .tool(.line)),
            QuickInsertCommand(name: "curve", action: .curve),
            QuickInsertCommand(name: "curved line", action: .curve),
            QuickInsertCommand(name: "shape library", action: .openLibrary),
            QuickInsertCommand(name: "library", action: .openLibrary),
            QuickInsertCommand(name: "image library", action: .openImageLibrary),
            QuickInsertCommand(name: "sticker", action: .openImageLibrary),
            QuickInsertCommand(name: "emoji", action: .openImageLibrary),
            QuickInsertCommand(name: "photos", action: .photos),
            QuickInsertCommand(name: "arrow", action: .tool(.arrow)),
            QuickInsertCommand(name: "connector", action: .tool(.arrow)),
            QuickInsertCommand(name: "pen", action: .tool(.pen)),
            QuickInsertCommand(name: "draw", action: .tool(.pen)),
            QuickInsertCommand(name: "highlighter", action: .tool(.highlighter)),
            QuickInsertCommand(name: "marker", action: .tool(.highlighter)),
            QuickInsertCommand(name: "eraser", action: .tool(.eraser)),
            QuickInsertCommand(name: "hand", action: .tool(.hand)),
            QuickInsertCommand(name: "pan", action: .tool(.hand)),
            QuickInsertCommand(name: "select", action: .tool(.select)),
            QuickInsertCommand(name: "pointer", action: .tool(.select)),
            QuickInsertCommand(name: "image", action: .media),
            QuickInsertCommand(name: "photo", action: .media),
            QuickInsertCommand(name: "pdf", action: .media),
            QuickInsertCommand(name: "file", action: .media)
        ]
        for kind in ShapeKind.allCases {
            list.append(QuickInsertCommand(name: kind.title.lowercased(), action: .shape(kind)))
        }
        return list
    }()

    /// Names that start with `query` come first, then names with a word starting
    /// with it, then names that contain it anywhere.
    static func matches(for query: String) -> [QuickInsertCommand] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        var ranked: [RankedCommand] = []
        for command in all {
            if let score = rank(of: command, query: q) {
                ranked.append(RankedCommand(command: command, rank: score))
            }
        }
        ranked.sort(by: RankedCommand.comesBefore)
        var result: [QuickInsertCommand] = ranked.map { (entry: RankedCommand) -> QuickInsertCommand in entry.command }
        // Then shapes from the shape library, such as "bird" or "rocket".
        let taken = Set(result.map(\.name))
        let library: [LibraryIcon] = ShapeLibrary.shared.search(q, limit: 30)
        var names = taken
        for icon in library {
            let name: String = icon.title.lowercased()
            if names.insert(name).inserted {
                result.append(QuickInsertCommand(name: name, action: .library(icon.name)))
            }
        }
        // And pictures from the image library, such as "pizza".
        let stickers: [Sticker] = StickerLibrary.shared.search(q, limit: 15)
        for sticker in stickers {
            let name: String = sticker.name.lowercased() + " picture"
            if names.insert(name).inserted {
                result.append(QuickInsertCommand(name: name, action: .sticker(sticker.file)))
            }
        }
        return result
    }

    private static func rank(of command: QuickInsertCommand, query: String) -> Int? {
        if command.name.hasPrefix(query) { return 0 }
        let words: [Substring] = command.name.split(separator: " ")
        for word in words where word.hasPrefix(query) { return 1 }
        if command.name.contains(query) { return 2 }
        return nil
    }
}

private struct RankedCommand {
    let command: QuickInsertCommand
    let rank: Int

    static func comesBefore(_ a: RankedCommand, _ b: RankedCommand) -> Bool {
        if a.rank != b.rank { return a.rank < b.rank }
        return a.command.name < b.command.name
    }
}

/// A small command field, opened with / on the board. Type part of a name;
/// the best match shows as grey text, Tab moves through the matches, Return
/// inserts and Escape closes. Works like Tab completion in Terminal.
final class QuickInsertView: NSView, NSTextFieldDelegate {
    var onChoose: ((QuickInsertCommand) -> Void)?
    var onCancel: (() -> Void)?

    private let field = NSTextField()
    private let ghost = NSTextField(labelWithString: "")
    private var matches: [QuickInsertCommand] = []
    private var selectedIndex = 0
    private var finished = false

    static let width: CGFloat = 280
    private static let fieldHeight: CGFloat = 36
    private static let rowHeight: CGFloat = 24
    private static let maxRows = 7
    private let font = NSFont.systemFont(ofSize: 15)

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.width, height: Self.fieldHeight))
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true

        for label in [ghost, field] {
            label.font = font
            label.isBordered = false
            label.isBezeled = false
            label.drawsBackground = false
            label.focusRingType = .none
            label.frame = CGRect(x: 34, y: 8, width: Self.width - 44, height: 20)
            addSubview(label)
        }
        ghost.textColor = .tertiaryLabelColor
        field.placeholderString = "Type an item or tool…"
        field.delegate = self
        field.cell?.usesSingleLineMode = true
        field.cell?.lineBreakMode = .byClipping
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func focus() {
        window?.makeFirstResponder(field)
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.withAlphaComponent(0.97).setFill()
        bounds.fill()
        NSColor.separatorColor.setStroke()
        let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        border.lineWidth = 1
        border.stroke()

        if let slash = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil) {
            slash.draw(in: CGRect(x: 12, y: 10, width: 15, height: 15), from: .zero, operation: .sourceOver,
                       fraction: 0.5, respectFlipped: true, hints: nil)
        }

        guard !matches.isEmpty else { return }
        NSColor.separatorColor.setFill()
        CGRect(x: 0, y: Self.fieldHeight, width: bounds.width, height: 1).fill()

        let visible = Array(matches.prefix(Self.maxRows))
        for (i, command) in visible.enumerated() {
            let rowTop: CGFloat = Self.fieldHeight + 4 + CGFloat(i) * Self.rowHeight
            let row = CGRect(x: 6, y: rowTop, width: bounds.width - 12, height: Self.rowHeight)
            let selected = i == selectedIndex
            if selected {
                NSColor.controlAccentColor.withAlphaComponent(0.85).setFill()
                NSBezierPath(roundedRect: row, xRadius: 6, yRadius: 6).fill()
            }
            let color: NSColor = selected ? .white : .labelColor
            if case .sticker(let file) = command.action, let sticker = StickerLibrary.shared.sticker(file: file),
               let picture = StickerLibrary.shared.image(for: sticker) {
                picture.draw(in: CGRect(x: row.minX + 7, y: row.minY + 4, width: 16, height: 16),
                             from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            } else if case .library(let name) = command.action, let icon = ShapeLibrary.shared.icon(named: name) {
                ShapeLibrary.image(for: icon.shape, size: 14, color: color)
                    .draw(in: CGRect(x: row.minX + 8, y: row.minY + 5, width: 14, height: 14),
                          from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            } else if let symbol = NSImage(systemSymbolName: command.symbolName, accessibilityDescription: nil) {
                let sizeConfig = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
                let colorConfig = NSImage.SymbolConfiguration(paletteColors: [color])
                let config: NSImage.SymbolConfiguration = sizeConfig.applying(colorConfig)
                let tinted: NSImage = symbol.withSymbolConfiguration(config) ?? symbol
                tinted.draw(in: CGRect(x: row.minX + 8, y: row.minY + 5, width: 14, height: 14),
                          from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13), .foregroundColor: color
            ]
            let text = NSAttributedString(string: command.name.capitalized, attributes: attributes)
            text.draw(at: CGPoint(x: row.minX + 30, y: row.minY + 4))
        }
    }

    // MARK: Matching

    private func update(keepSelection: Bool = false) {
        let typed = field.stringValue
        matches = QuickInsertCommand.matches(for: typed)
        if !keepSelection { selectedIndex = 0 }
        let lastRow: Int = min(matches.count, Self.maxRows) - 1
        selectedIndex = matches.isEmpty ? 0 : min(selectedIndex, lastRow)
        updateGhost()
        let rows = min(matches.count, Self.maxRows)
        var height: CGFloat = Self.fieldHeight
        if rows > 0 { height += CGFloat(rows) * Self.rowHeight + 8 }
        setFrameSize(CGSize(width: Self.width, height: height))
        needsDisplay = true
    }

    /// Shows the rest of the selected name in grey after what was typed.
    private func updateGhost() {
        let typed = field.stringValue
        guard !typed.isEmpty, matches.indices.contains(selectedIndex) else {
            ghost.attributedStringValue = NSAttributedString(string: "")
            return
        }
        let name: String = matches[selectedIndex].name
        let hidden: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.clear]
        let grey: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.tertiaryLabelColor]
        let attributed = NSMutableAttributedString()
        if name.hasPrefix(typed.lowercased()) {
            // The typed part is drawn by the field itself, so it is clear here.
            let rest = String(name.dropFirst(typed.count))
            attributed.append(NSAttributedString(string: typed, attributes: hidden))
            attributed.append(NSAttributedString(string: rest, attributes: grey))
        } else {
            let typedPart: String = typed + "  "
            let suggestion: String = "→ " + name
            attributed.append(NSAttributedString(string: typedPart, attributes: hidden))
            attributed.append(NSAttributedString(string: suggestion, attributes: grey))
        }
        ghost.attributedStringValue = attributed
    }

    private func choose() {
        guard !finished else { return }
        guard matches.indices.contains(selectedIndex) else {
            NSSound.beep()
            return
        }
        finished = true
        onChoose?(matches[selectedIndex])
    }

    private func cancel() {
        guard !finished else { return }
        finished = true
        onCancel?()
    }

    // MARK: NSTextFieldDelegate

    func controlTextDidChange(_ obj: Notification) {
        update()
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        // Clicking somewhere else closes Quick Insert.
        DispatchQueue.main.async { [weak self] in
            self?.cancel()
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        let count = min(matches.count, Self.maxRows)
        switch commandSelector {
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.moveDown(_:)):
            if count > 0 {
                selectedIndex = (selectedIndex + 1) % count
                updateGhost()
                needsDisplay = true
            }
            return true
        case #selector(NSResponder.insertBacktab(_:)), #selector(NSResponder.moveUp(_:)):
            if count > 0 {
                selectedIndex = (selectedIndex - 1 + count) % count
                updateGhost()
                needsDisplay = true
            }
            return true
        case #selector(NSResponder.insertNewline(_:)):
            choose()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            cancel()
            return true
        default:
            return false
        }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let offset: CGFloat = p.y - Self.fieldHeight - 4
        let row = Int(offset / Self.rowHeight)
        if p.y > Self.fieldHeight, row >= 0, row < min(matches.count, Self.maxRows) {
            selectedIndex = row
            choose()
        }
    }
}
