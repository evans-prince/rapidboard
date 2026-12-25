import AppKit

extension BoardEditor {
    // MARK: - Scenes

    /// Saves what's on screen now as a scene.
    func addScene() {
        let name = "Scene \(board.scenes.count + 1)"
        board.scenes.append(BoardScene(id: UUID(), name: name, rect: visibleBoardRect))
        currentSceneIndex = board.scenes.count - 1
        didChange()
    }

    func goToScene(_ scene: BoardScene) {
        guard let index = board.scenes.firstIndex(where: { $0.id == scene.id }) else { return }
        currentSceneIndex = index
        canvas?.endTextEditing()
        let rect = scene.rect
        let z = min(viewportSize.width / max(rect.width, 1), viewportSize.height / max(rect.height, 1))
        let targetZoom = min(max(z, Self.minZoom), Self.maxZoom)
        let targetOffset = CGPoint(x: viewportSize.width / 2 - rect.midX * targetZoom,
                                   y: viewportSize.height / 2 - rect.midY * targetZoom)
        animateViewport(toZoom: targetZoom, offset: targetOffset)
    }

    /// Glides the view to a new zoom and position, like Freeform's scene transitions.
    func animateViewport(toZoom targetZoom: CGFloat, offset targetOffset: CGPoint, duration: Double = 0.45) {
        sceneAnimation?.invalidate()
        let startZoom = zoom
        let startOffset = offset
        // Work out the board point under the middle of the view at the start and the end,
        // and move between them while zooming, so the view doesn't swing sideways.
        let mid = CGPoint(x: viewportSize.width / 2, y: viewportSize.height / 2)
        let startCenter = CGPoint(x: (mid.x - startOffset.x) / startZoom, y: (mid.y - startOffset.y) / startZoom)
        let endCenter = CGPoint(x: (mid.x - targetOffset.x) / targetZoom, y: (mid.y - targetOffset.y) / targetZoom)
        let began = Date()
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            let raw: Double = min(1, Date().timeIntervalSince(began) / duration)
            let t = CGFloat(raw < 0.5 ? 2 * raw * raw : 1 - pow(-2 * raw + 2, 2) / 2)
            let z: CGFloat = exp(log(startZoom) + (log(targetZoom) - log(startZoom)) * t)
            let cx: CGFloat = startCenter.x + (endCenter.x - startCenter.x) * t
            let cy: CGFloat = startCenter.y + (endCenter.y - startCenter.y) * t
            self.zoom = z
            self.offset = CGPoint(x: mid.x - cx * z, y: mid.y - cy * z)
            if raw >= 1 {
                self.zoom = targetZoom
                self.offset = targetOffset
                timer.invalidate()
                self.sceneAnimation = nil
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        sceneAnimation = timer
    }

    /// Moves a scene one place earlier or later in the list.
    func moveScene(_ scene: BoardScene, by step: Int) {
        guard let index = board.scenes.firstIndex(where: { $0.id == scene.id }) else { return }
        let target = index + step
        guard board.scenes.indices.contains(target) else { return }
        board.scenes.swapAt(index, target)
        currentSceneIndex = nil
        didChange()
    }

    func nextScene() {
        guard !board.scenes.isEmpty else { return }
        let next = currentSceneIndex.map { ($0 + 1) % board.scenes.count } ?? 0
        goToScene(board.scenes[next])
    }

    func previousScene() {
        guard !board.scenes.isEmpty else { return }
        let count = board.scenes.count
        let previous = currentSceneIndex.map { ($0 - 1 + count) % count } ?? count - 1
        goToScene(board.scenes[previous])
    }

    func renameScene(_ scene: BoardScene, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = board.scenes.firstIndex(where: { $0.id == scene.id }) else { return }
        board.scenes[index].name = trimmed
        didChange()
    }

    /// Replaces a scene's view with what's on screen now.
    func updateScene(_ scene: BoardScene) {
        guard let index = board.scenes.firstIndex(where: { $0.id == scene.id }) else { return }
        board.scenes[index].rect = visibleBoardRect
        didChange()
    }

    func deleteScene(_ scene: BoardScene) {
        board.scenes.removeAll { $0.id == scene.id }
        currentSceneIndex = nil
        didChange()
    }

    // MARK: - Find on board

    /// Items whose text, table cells, file name or link contain `query`, in reading order.
    func findMatches(_ query: String) -> [UUID] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        return board.items
            .filter { item in
                var haystack = [item.text, item.fileName ?? "", item.link ?? ""]
                if let table = item.table { haystack += table.cells.flatMap { $0 } }
                return haystack.contains { $0.localizedCaseInsensitiveContains(q) }
            }
            .sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
            .map(\.id)
    }

    /// Replaces every match of `query` in one item's text (or table cells). Returns true if it changed.
    @discardableResult
    func replace(_ query: String, with replacement: String, in id: UUID) -> Bool {
        replace(query, with: replacement, ids: [id], actionName: "Replace") > 0
    }

    /// Replaces every match on the board, as one undo step. Returns how many items changed.
    @discardableResult
    func replaceAll(_ query: String, with replacement: String) -> Int {
        replace(query, with: replacement, ids: Set(board.items.map(\.id)), actionName: "Replace All")
    }

    private func replace(_ query: String, with replacement: String, ids: Set<UUID>, actionName: String) -> Int {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return 0 }
        canvas?.endTextEditing()
        var changed = 0
        modify(actionName) { items in
            for i in items.indices where ids.contains(items[i].id) && !items[i].locked {
                var touched = false
                let newText = items[i].text.replacingOccurrences(of: q, with: replacement, options: .caseInsensitive)
                if newText != items[i].text {
                    items[i].text = newText
                    touched = true
                }
                if var table = items[i].table {
                    for r in table.cells.indices {
                        for c in table.cells[r].indices {
                            let cell = table.cells[r][c]
                            let replaced = cell.replacingOccurrences(of: q, with: replacement, options: .caseInsensitive)
                            if replaced != cell {
                                table.cells[r][c] = replaced
                                touched = true
                            }
                        }
                    }
                    items[i].table = table
                }
                if touched { changed += 1 }
            }
        }
        return changed
    }

    /// Selects an item and brings it into view.
    func reveal(_ id: UUID) {
        guard let item = item(id) else { return }
        selection = expandGroups([id])
        let bounds = BoardRenderer.visualBounds(of: item, items: lookup)
        if !visibleBoardRect.insetBy(dx: 40, dy: 40).contains(bounds) || zoom < 0.5 {
            let z = max(zoom, 1)
            zoom = min(z, Self.maxZoom)
            offset = CGPoint(x: viewportSize.width / 2 - bounds.midX * zoom, y: viewportSize.height / 2 - bounds.midY * zoom)
        }
    }
}
