import AppKit

/// Text measuring and drawing shared by the canvas, the text editor and exports.
enum TextLayout {
    static let minimumFontSize: CGFloat = 8
    static let textBoxPadding: CGFloat = 4
    static let stickyPadding: CGFloat = 14
    static let cardPadding: CGFloat = 16
    static let minimumCardHeight: CGFloat = 60

    // MARK: Fonts and attributes

    static func font(for style: TextStyle, size: CGFloat) -> NSFont {
        let manager = NSFontManager.shared
        var traits: NSFontTraitMask = []
        if style.bold { traits.insert(.boldFontMask) }
        if style.italic { traits.insert(.italicFontMask) }

        if let family = style.fontFamily,
           let font = manager.font(withFamily: family, traits: traits, weight: style.bold ? 9 : 5, size: size) {
            return font
        }
        var font = NSFont.systemFont(ofSize: size, weight: style.bold ? .bold : .regular)
        if style.italic {
            font = manager.convert(font, toHaveTrait: .italicFontMask)
        }
        return font
    }

    static func attributes(for style: TextStyle, fontSize: CGFloat) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        switch style.alignment {
        case .left: paragraph.alignment = .left
        case .center: paragraph.alignment = .center
        case .right: paragraph.alignment = .right
        }
        paragraph.lineBreakMode = .byWordWrapping
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font(for: style, size: fontSize),
            .foregroundColor: style.color.nsColor,
            .paragraphStyle: paragraph
        ]
        if style.underline { attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if style.strikethrough { attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return attrs
    }

    static func attributedString(_ text: String, style: TextStyle, fontSize: CGFloat) -> NSAttributedString {
        let base = NSAttributedString(string: text, attributes: attributes(for: style, fontSize: fontSize))
        let found = links(in: text)
        guard !found.isEmpty else { return base }
        // Web addresses typed in text show blue and underlined; ⌘-click opens them.
        let styled = NSMutableAttributedString(attributedString: base)
        for link in found {
            styled.addAttributes([.foregroundColor: NSColor.linkColor,
                                  .underlineStyle: NSUnderlineStyle.single.rawValue], range: link.range)
        }
        return styled
    }

    // MARK: Links in text

    private static let linkDetector: NSDataDetector? =
        try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    private static let linkCache = NSCache<NSString, NSArray>()

    struct TextLink {
        let range: NSRange
        let url: URL
    }

    /// Web addresses in `text`, found the same way Mail and Notes find them.
    static func links(in text: String) -> [TextLink] {
        guard text.contains("."), let detector = linkDetector else { return [] }
        let key = text as NSString
        if let cached = linkCache.object(forKey: key) as? [NSValue] {
            return cached.compactMap { value -> TextLink? in
                let range = value.rangeValue
                guard let url = webURL(from: (text as NSString).substring(with: range)) else { return nil }
                return TextLink(range: range, url: url)
            }
        }
        var result: [TextLink] = []
        let matches = detector.matches(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length))
        for match in matches {
            guard let url = match.url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
                continue
            }
            result.append(TextLink(range: match.range, url: url))
        }
        linkCache.setObject(result.map { NSValue(range: $0.range) } as NSArray, forKey: key)
        return result
    }

    private static func webURL(from string: String) -> URL? {
        let lower = string.lowercased()
        let full = lower.hasPrefix("http://") || lower.hasPrefix("https://") ? string : "https://" + string
        return URL(string: full)
    }

    /// The character of the item's text under a board point, if the point is on the text.
    static func characterIndex(at bp: CGPoint, in item: BoardItem) -> Int? {
        guard !item.text.isEmpty else { return nil }
        let local = bp.rotated(by: -item.rotation, around: item.center)
        let fontSize = effectiveFontSize(for: item)
        let block = textBlockRect(for: item, fontSize: fontSize)
        guard block.insetBy(dx: -2, dy: -2).contains(local) else { return nil }
        let storage = NSTextStorage(attributedString: attributedString(item.text, style: item.textStyle, fontSize: fontSize))
        let container = NSTextContainer(size: CGSize(width: block.width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        let manager = NSLayoutManager()
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        let point = CGPoint(x: local.x - block.minX, y: local.y - block.minY)
        var fraction: CGFloat = 0
        let glyph = manager.glyphIndex(for: point, in: container, fractionOfDistanceThroughGlyph: &fraction)
        let glyphRect = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        guard glyphRect.insetBy(dx: -3, dy: -2).contains(point) else { return nil }
        return manager.characterIndexForGlyph(at: glyph)
    }

    // MARK: Measuring

    static func textHeight(_ text: String, style: TextStyle, fontSize: CGFloat, width: CGFloat) -> CGFloat {
        // An empty string still takes one line, so the caret has room.
        let sample = text.isEmpty ? " " : (text.hasSuffix("\n") ? text + " " : text)
        let attributed = attributedString(sample, style: style, fontSize: fontSize)
        let rect = attributed.boundingRect(with: CGSize(width: max(1, width), height: .greatestFiniteMagnitude),
                                           options: [.usesLineFragmentOrigin, .usesFontLeading])
        return ceil(rect.height)
    }

    /// The largest font size, up to the style's size, at which the text fits.
    /// Sticky notes shrink their text this way as you type.
    static func fittingFontSize(_ text: String, style: TextStyle, in size: CGSize) -> CGFloat {
        let maxSize = style.fontSize
        guard !text.isEmpty, size.width > 1, size.height > 1 else { return maxSize }
        let key = FitKey(text: text, style: style, width: size.width.rounded(), height: size.height.rounded())
        if let cached = fitCache[key] { return cached }
        let result = computeFittingFontSize(text, style: style, in: size)
        if fitCache.count > 2_000 { fitCache.removeAll() }
        fitCache[key] = result
        return result
    }

    private struct FitKey: Hashable {
        var text: String
        var style: TextStyle
        var width: CGFloat
        var height: CGFloat
    }

    private static var fitCache: [FitKey: CGFloat] = [:]

    private static func computeFittingFontSize(_ text: String, style: TextStyle, in size: CGSize) -> CGFloat {
        let maxSize = style.fontSize
        if textHeight(text, style: style, fontSize: maxSize, width: size.width) <= size.height
            && longestWordFits(text, style: style, fontSize: maxSize, width: size.width) {
            return maxSize
        }
        var low = minimumFontSize, high = maxSize
        for _ in 0..<10 {
            let mid = (low + high) / 2
            if textHeight(text, style: style, fontSize: mid, width: size.width) <= size.height
                && longestWordFits(text, style: style, fontSize: mid, width: size.width) {
                low = mid
            } else {
                high = mid
            }
        }
        return floor(low * 2) / 2
    }

    private static func longestWordFits(_ text: String, style: TextStyle, fontSize: CGFloat, width: CGFloat) -> Bool {
        let words = text.split(whereSeparator: { $0 == " " || $0 == "\n" })
        guard let longest = words.max(by: { $0.count < $1.count }) else { return true }
        let attributed = attributedString(String(longest), style: style, fontSize: fontSize)
        return attributed.size().width <= width + 0.5
    }

    // MARK: Layout of items

    /// The rect text is laid out in, in board coordinates (unrotated).
    static func textContainerRect(for item: BoardItem) -> CGRect {
        let rect: CGRect
        switch item.kind {
        case .sticky:
            rect = item.frame.insetBy(dx: stickyPadding, dy: stickyPadding)
        case .text:
            rect = item.frame.insetBy(dx: textBoxPadding, dy: textBoxPadding)
        case .card:
            rect = item.frame.insetBy(dx: cardPadding, dy: cardPadding)
        case .shape:
            if item.shape == .speechBubble && item.tail != nil {
                rect = item.frame.insetBy(dx: item.frame.width * 0.15, dy: item.frame.height * 0.18)
            } else if item.libraryShape != nil || item.outline != nil {
                rect = item.frame.insetBy(dx: item.frame.width * 0.2, dy: item.frame.height * 0.2)
            } else {
                rect = ShapePaths.textRect(for: item.shape ?? .rectangle, in: item.frame)
            }
        default:
            rect = item.frame
        }
        return CGRect(x: rect.minX, y: rect.minY, width: max(1, rect.width), height: max(1, rect.height))
    }

    /// Font size actually used to draw the item's text.
    static func effectiveFontSize(for item: BoardItem) -> CGFloat {
        switch item.kind {
        case .sticky, .shape:
            if item.autosizeText == false { return item.textStyle.fontSize }
            return fittingFontSize(item.text, style: item.textStyle, in: textContainerRect(for: item).size)
        default:
            return item.textStyle.fontSize
        }
    }

    /// Text boxes and cards grow and shrink to fit their text.
    static func fittedTextBoxHeight(for item: BoardItem) -> CGFloat {
        let padding = item.kind == .card ? cardPadding : textBoxPadding
        let width = max(1, item.frame.width - padding * 2)
        let height = textHeight(item.text, style: item.textStyle, fontSize: item.textStyle.fontSize, width: width)
            + padding * 2
        return item.kind == .card ? max(minimumCardHeight, height) : height
    }

    /// Text in sticky notes and shapes is centered vertically; text boxes and cards start at the top.
    static func centersVertically(_ item: BoardItem) -> Bool {
        !item.autoHeight
    }

    /// True when the item's text sits straight on the board rather than on a colored fill,
    /// so default black text should turn light on a dark board.
    static func textSitsOnBoard(_ item: BoardItem) -> Bool {
        (item.kind == .text || item.kind == .shape) && item.fill == nil
    }

    /// The text style as drawn, with default black turned light on a dark board when needed.
    static func displayStyle(for item: BoardItem, dark: Bool) -> TextStyle {
        var style = item.textStyle
        if textSitsOnBoard(item) {
            style.color = style.color.adapted(dark: dark)
        } else if dark {
            // On a dark board fills get deeper, so default black text turns light where needed.
            let base: RGBA? = item.kind == .sticky ? (item.fill ?? Palette.stickyColors[0])
                : item.kind == .card ? (item.fill ?? Palette.white) : item.fill
            if let base, base.adaptedFill(dark: true).isDark {
                style.color = style.color.adapted(dark: true)
            }
        }
        return style
    }

    /// Where the text block sits inside its container, in board coordinates.
    static func textBlockRect(for item: BoardItem, fontSize: CGFloat) -> CGRect {
        let container = textContainerRect(for: item)
        guard centersVertically(item) else { return container }
        let height = min(container.height,
                         textHeight(item.text, style: item.textStyle, fontSize: fontSize, width: container.width))
        switch item.textVertical {
        case "top":
            return CGRect(x: container.minX, y: container.minY, width: container.width, height: height)
        case "bottom":
            return CGRect(x: container.minX, y: container.maxY - height, width: container.width, height: height)
        default:
            return CGRect(x: container.minX, y: container.midY - height / 2, width: container.width, height: height)
        }
    }

    // MARK: Drawing

    /// Draws an item's text. The current NSGraphicsContext must be flipped and
    /// already transformed into board coordinates.
    static func drawText(of item: BoardItem, dark: Bool = false) {
        guard !item.text.isEmpty else { return }
        let fontSize = effectiveFontSize(for: item)
        let block = textBlockRect(for: item, fontSize: fontSize)
        let attributed = attributedString(item.text, style: displayStyle(for: item, dark: dark), fontSize: fontSize)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: item.frame).addClip()
        attributed.draw(with: block, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Font families offered in the format bar.
    static let commonFamilies: [String] = [
        "Helvetica Neue", "Avenir Next", "Georgia", "Times New Roman", "Menlo",
        "Marker Felt", "Noteworthy", "Chalkboard SE", "Futura", "Gill Sans", "Baskerville", "American Typewriter"
    ]

    static var availableFamilies: [String] {
        let installed = Set(NSFontManager.shared.availableFontFamilies)
        return commonFamilies.filter { installed.contains($0) }
    }
}
