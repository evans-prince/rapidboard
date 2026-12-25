import AppKit

enum AlignmentEdge: CaseIterable {
    case left, centerX, right, top, centerY, bottom

    var title: String {
        switch self {
        case .left: return "Align Left Edges"
        case .centerX: return "Align Centers"
        case .right: return "Align Right Edges"
        case .top: return "Align Top Edges"
        case .centerY: return "Align Middles"
        case .bottom: return "Align Bottom Edges"
        }
    }
}

extension BoardEditor {
    // MARK: Duplicate

    func duplicateSelection() {
        let selected = selectedItems
        guard !selected.isEmpty else { return }
        canvas?.endTextEditing()
        let copies = Self.cloned(selected, offsetBy: CGPoint(x: 24, y: 24), lookup: lookup)
        insert(copies, actionName: "Duplicate")
    }

    /// Copies items with new ids. Groups and connector links inside the set are
    /// kept; links to items outside the set become free ends where they were.
    static func cloned(_ items: [BoardItem], offsetBy delta: CGPoint, lookup: [UUID: BoardItem]) -> [BoardItem] {
        var idMap: [UUID: UUID] = [:]
        for item in items { idMap[item.id] = UUID() }
        var groupMap: [UUID: UUID] = [:]
        return items.map { item -> BoardItem in
            var copy = item
            copy.id = idMap[item.id] ?? UUID()
            if let group = item.groupID {
                if groupMap[group] == nil { groupMap[group] = UUID() }
                copy.groupID = groupMap[group]
            }
            copy.frame = item.frame.offsetBy(dx: delta.x, dy: delta.y)
            copy.locked = false
            if var data = item.connector {
                data.start = remap(data.start, idMap: idMap, lookup: lookup, delta: delta)
                data.end = remap(data.end, idMap: idMap, lookup: lookup, delta: delta)
                copy.connector = data
            }
            return copy
        }
    }

    private static func remap(_ end: ConnectorEnd, idMap: [UUID: UUID], lookup: [UUID: BoardItem],
                              delta: CGPoint) -> ConnectorEnd {
        if let id = end.itemID, let newID = idMap[id] {
            var copy = end
            copy.itemID = newID
            copy.point = end.point + delta
            return copy
        }
        let resolved = ConnectorGeometry.resolve(end, items: lookup).point
        return .free(resolved + delta)
    }

    // MARK: Groups and locking

    var canGroup: Bool {
        selectedItems.filter { !$0.locked }.count >= 2
    }

    /// True when the selection is exactly one group, as after Group.
    var selectionIsOneGroup: Bool {
        let items = selectedItems
        guard items.count >= 2, let group = items.first?.groupID,
              items.allSatisfy({ $0.groupID == group }) else { return false }
        return board.items.filter { $0.groupID == group }.count == items.count
    }

    var canUngroup: Bool {
        selectedItems.contains { $0.groupID != nil && !$0.locked }
    }

    func groupSelection() {
        guard canGroup else { return }
        let group = UUID()
        modifySelected("Group") { $0.groupID = group }
    }

    func ungroupSelection() {
        guard canUngroup else { return }
        modifySelected("Ungroup") { $0.groupID = nil }
    }

    var selectionIsLocked: Bool {
        let items = selectedItems
        return !items.isEmpty && items.allSatisfy(\.locked)
    }

    func toggleLock() {
        guard hasSelection else { return }
        let lock = !selectionIsLocked
        canvas?.endTextEditing()
        modifySelected(lock ? "Lock" : "Unlock", includeLocked: true) { $0.locked = lock }
    }

    // MARK: Stacking order

    func bringToFront() {
        let ids = selection
        modify("Bring to Front") { items in
            let moving = items.filter { ids.contains($0.id) }
            items.removeAll { ids.contains($0.id) }
            items.append(contentsOf: moving)
        }
    }

    func sendToBack() {
        let ids = selection
        modify("Send to Back") { items in
            let moving = items.filter { ids.contains($0.id) }
            items.removeAll { ids.contains($0.id) }
            items.insert(contentsOf: moving, at: 0)
        }
    }

    func bringForward() {
        let ids = selection
        modify("Bring Forward") { items in
            guard items.count > 1 else { return }
            for i in stride(from: items.count - 2, through: 0, by: -1)
            where ids.contains(items[i].id) && !ids.contains(items[i + 1].id) {
                items.swapAt(i, i + 1)
            }
        }
    }

    func sendBackward() {
        let ids = selection
        modify("Send Backward") { items in
            guard items.count > 1 else { return }
            for i in 1..<items.count where ids.contains(items[i].id) && !ids.contains(items[i - 1].id) {
                items.swapAt(i, i - 1)
            }
        }
    }

    // MARK: Align and distribute

    private var arrangeableSelection: [BoardItem] {
        selectedItems.filter { !$0.locked && !$0.isConnector }
    }

    var canAlign: Bool { arrangeableSelection.count >= 2 }
    var canDistribute: Bool { arrangeableSelection.count >= 3 }

    func align(_ edge: AlignmentEdge) {
        let targets = arrangeableSelection
        guard targets.count >= 2,
              let all = targets.map({ $0.frame.rotatedBounds($0.rotation) }).unionRect else { return }
        let ids = Set(targets.map(\.id))
        modify(edge.title) { items in
            for i in items.indices where ids.contains(items[i].id) {
                let b = items[i].frame.rotatedBounds(items[i].rotation)
                var dx: CGFloat = 0, dy: CGFloat = 0
                switch edge {
                case .left: dx = all.minX - b.minX
                case .centerX: dx = all.midX - b.midX
                case .right: dx = all.maxX - b.maxX
                case .top: dy = all.minY - b.minY
                case .centerY: dy = all.midY - b.midY
                case .bottom: dy = all.maxY - b.maxY
                }
                items[i].frame = items[i].frame.offsetBy(dx: dx, dy: dy)
            }
        }
    }

    /// Spaces item centers evenly between the first and last item.
    func distribute(horizontally: Bool) {
        let targets = arrangeableSelection.sorted {
            horizontally ? $0.frame.midX < $1.frame.midX : $0.frame.midY < $1.frame.midY
        }
        guard targets.count >= 3, let first = targets.first, let last = targets.last else { return }
        let start = horizontally ? first.frame.midX : first.frame.midY
        let end = horizontally ? last.frame.midX : last.frame.midY
        let step = (end - start) / CGFloat(targets.count - 1)
        var targetCenters: [UUID: CGFloat] = [:]
        for (i, item) in targets.enumerated() {
            targetCenters[item.id] = start + step * CGFloat(i)
        }
        modify(horizontally ? "Distribute Horizontally" : "Distribute Vertically") { items in
            for i in items.indices {
                guard let center = targetCenters[items[i].id] else { continue }
                let frame = items[i].frame
                if horizontally {
                    items[i].frame = frame.offsetBy(dx: center - frame.midX, dy: 0)
                } else {
                    items[i].frame = frame.offsetBy(dx: 0, dy: center - frame.midY)
                }
            }
        }
    }
}
