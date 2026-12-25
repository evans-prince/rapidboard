import AppKit

/// Geometry and drawing for table items. Rows share the height equally and
/// columns share the width equally; resizing the table resizes every cell.
enum TableLayout {
    static let cellPadding: CGFloat = 6

    static func data(of item: BoardItem) -> TableData {
        var data = item.table ?? TableData(rows: 1, columns: 1)
        data.normalize()
        return data
    }

    /// A cell's rect in board coordinates (unrotated).
    static func cellRect(of item: BoardItem, row: Int, column: Int) -> CGRect {
        let table = data(of: item)
        let w = item.frame.width / CGFloat(table.columns)
        let h = item.frame.height / CGFloat(table.rows)
        return CGRect(x: item.frame.minX + CGFloat(column) * w, y: item.frame.minY + CGFloat(row) * h,
                      width: w, height: h)
    }

    /// The cell under an unrotated board point, if any.
    static func cell(at point: CGPoint, in item: BoardItem) -> (row: Int, column: Int)? {
        guard item.frame.contains(point) else { return nil }
        let table = data(of: item)
        let column = Int((point.x - item.frame.minX) / (item.frame.width / CGFloat(table.columns)))
        let row = Int((point.y - item.frame.minY) / (item.frame.height / CGFloat(table.rows)))
        return (min(max(row, 0), table.rows - 1), min(max(column, 0), table.columns - 1))
    }

    /// Where a cell's text is laid out.
    static func textRect(of item: BoardItem, row: Int, column: Int) -> CGRect {
        let rect = cellRect(of: item, row: row, column: column).insetBy(dx: cellPadding, dy: cellPadding / 2)
        return CGRect(x: rect.minX, y: rect.minY, width: max(1, rect.width), height: max(1, rect.height))
    }

    /// Header cells are bold.
    static func style(of item: BoardItem, row: Int, dark: Bool) -> TextStyle {
        var style = item.textStyle
        if data(of: item).hasHeader && row == 0 { style.bold = true }
        if let fill = item.fill {
            if dark && fill.adaptedFill(dark: true).isDark { style.color = style.color.adapted(dark: true) }
        } else {
            style.color = style.color.adapted(dark: dark)
        }
        return style
    }

    /// The text block inside a cell, centered vertically.
    static func textBlockRect(of item: BoardItem, row: Int, column: Int, text: String, dark: Bool) -> CGRect {
        let container = textRect(of: item, row: row, column: column)
        let cellStyle = Self.style(of: item, row: row, dark: dark)
        let height = min(container.height,
                         TextLayout.textHeight(text, style: cellStyle, fontSize: cellStyle.fontSize, width: container.width))
        return CGRect(x: container.minX, y: container.midY - height / 2, width: container.width, height: height)
    }

    /// Draws the table. The context is in board coordinates and already rotated.
    static func draw(_ item: BoardItem, in ctx: CGContext, hiddenCell: (row: Int, column: Int)?, dark: Bool) {
        let table = data(of: item)
        let frame = item.frame

        let radius: CGFloat = min(12, frame.width / 4, frame.height / 4)
        let outline = CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)

        ctx.saveGState()
        ctx.addPath(outline)
        ctx.clip()
        if let fill = item.fill {
            ctx.setFillColor(fill.adaptedFill(dark: dark).cgColor)
            ctx.fill(frame)
        }
        if table.hasHeader {
            let header = cellRect(of: item, row: 0, column: 0)
            let headerRect = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: header.height)
            let headerTint: RGBA = item.fill == nil ? Palette.gridLine.withAlpha(dark ? 0.15 : 0.6)
                : (dark ? RGBA(hex: 0xFFFFFF, alpha: 0.08) : RGBA(hex: 0x000000, alpha: 0.06))
            ctx.setFillColor(headerTint.cgColor)
            ctx.fill(headerRect)
        }
        ctx.restoreGState()

        let defaultLine = RGBA(hex: 0xB8B8BD)
        let baseLine: RGBA = item.stroke ?? defaultLine
        let lineColor: RGBA = (dark && baseLine == defaultLine) ? RGBA(hex: 0x4A4A4E) : baseLine.adapted(dark: dark)
        let borders: TableBorders = table.borders ?? .all
        ctx.setStrokeColor(lineColor.cgColor)
        ctx.setLineWidth(max(0.5, item.strokeWidth))
        if borders == .all || borders == .outside {
            ctx.addPath(outline)
            ctx.strokePath()
        }
        let drawVertical: Bool = borders == .all || borders == .inside || borders == .vertical
        let drawHorizontal: Bool = borders == .all || borders == .inside || borders == .horizontal
        if drawVertical {
            for c in 1..<max(table.columns, 1) where table.columns > 1 {
                let x: CGFloat = frame.minX + frame.width * CGFloat(c) / CGFloat(table.columns)
                ctx.move(to: CGPoint(x: x, y: frame.minY))
                ctx.addLine(to: CGPoint(x: x, y: frame.maxY))
            }
        }
        if drawHorizontal {
            for r in 1..<max(table.rows, 1) where table.rows > 1 {
                let y: CGFloat = frame.minY + frame.height * CGFloat(r) / CGFloat(table.rows)
                ctx.move(to: CGPoint(x: frame.minX, y: y))
                ctx.addLine(to: CGPoint(x: frame.maxX, y: y))
            }
        }
        ctx.strokePath()

        for r in 0..<table.rows {
            for c in 0..<table.columns {
                if let hidden = hiddenCell, hidden.row == r, hidden.column == c { continue }
                let text = table.text(r, c)
                guard !text.isEmpty else { continue }
                let cellStyle = Self.style(of: item, row: r, dark: dark)
                let block = textBlockRect(of: item, row: r, column: c, text: text, dark: dark)
                let attributed = TextLayout.attributedString(text, style: cellStyle, fontSize: cellStyle.fontSize)
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(rect: cellRect(of: item, row: r, column: c)).addClip()
                attributed.draw(with: block, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                NSGraphicsContext.restoreGraphicsState()
            }
        }
    }
}
