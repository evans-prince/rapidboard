import Foundation

/// What a click and drag on the canvas does.
enum Tool: String, CaseIterable {
    case select, hand, line, arrow, pen, highlighter, eraser, lasso
    /// Draws your own shape point by point (Draw with Pen in the shape menu).
    case shapePen

    var title: String {
        switch self {
        case .select: return "Select"
        case .hand: return "Hand"
        case .line: return "Line"
        case .arrow: return "Arrow"
        case .pen: return "Pen"
        case .highlighter: return "Highlighter"
        case .eraser: return "Eraser"
        case .lasso: return "Lasso Select"
        case .shapePen: return "Draw Shape"
        }
    }

    var symbolName: String {
        switch self {
        case .select: return "cursorarrow"
        case .hand: return "hand.raised"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .eraser: return "eraser"
        case .lasso: return "lasso"
        case .shapePen: return "pencil.and.outline"
        }
    }

    var isDrawingTool: Bool { self == .pen || self == .highlighter || self == .eraser || self == .lasso }
}
