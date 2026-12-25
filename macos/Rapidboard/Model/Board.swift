import CoreGraphics
import Foundation

enum BoardBackground: String, Codable, CaseIterable, Identifiable {
    case plain, grid, dots

    var id: String { rawValue }

    var title: String {
        switch self {
        case .plain: return "None"
        case .grid: return "Grid"
        case .dots: return "Dots"
        }
    }
}

/// Where the user was looking when the board was last saved.
struct Viewport: Codable, Equatable {
    var offset: CGPoint
    var zoom: CGFloat
}

/// A saved view of part of the board, to jump back to or step through like slides.
struct BoardScene: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    /// The board rect the scene shows.
    var rect: CGRect
}

struct Board: Identifiable, Equatable {
    var id: UUID
    var title: String
    var created: Date
    var modified: Date
    var items: [BoardItem]
    var background: BoardBackground
    var viewport: Viewport?
    var scenes: [BoardScene] = []
    /// A fixed board color, or nil to follow light and dark mode.
    var canvasColor: RGBA? = nil

    init(id: UUID = UUID(), title: String, items: [BoardItem] = [],
         background: BoardBackground = .plain, viewport: Viewport? = nil) {
        self.id = id
        self.title = title
        self.created = Date()
        self.modified = Date()
        self.items = items
        self.background = background
        self.viewport = viewport
    }
}

extension Board: Codable {
    enum CodingKeys: String, CodingKey {
        case id, title, created, modified, items, background, viewport, scenes, canvasColor
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, default: UUID())
        title = c.value(.title, default: "Untitled")
        created = c.value(.created, default: Date())
        modified = c.value(.modified, default: Date())
        items = try c.decode([BoardItem].self, forKey: .items)
        background = c.value(.background, default: .plain)
        viewport = c.optionalValue(.viewport)
        scenes = c.value(.scenes, default: [])
        canvasColor = c.optionalValue(.canvasColor)
    }
}
