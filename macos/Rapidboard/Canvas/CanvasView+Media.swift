import AppKit
import AVKit

/// An image view that lets clicks through to the board, used to play animated GIFs.
final class PassThroughImageView: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// A video or audio player on the board with a small close button.
final class MediaPlayerContainer: NSView {
    let playerView = AVPlayerView()
    var onClose: (() -> Void)?

    init(url: URL, isVideo: Bool) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = isVideo ? 10 : 18
        layer?.masksToBounds = true
        playerView.player = AVPlayer(url: url)
        playerView.controlsStyle = .inline
        playerView.showsFullScreenToggleButton = isVideo
        playerView.autoresizingMask = [.width, .height]
        addSubview(playerView)

        let close = NSButton(image: NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Stop")
                             ?? NSImage(), target: self, action: #selector(closeTapped))
        close.isBordered = false
        close.contentTintColor = .white
        close.frame = CGRect(x: 0, y: 0, width: 22, height: 22)
        close.autoresizingMask = [.minXMargin, .maxYMargin]
        close.toolTip = "Stop playing"
        addSubview(close)
        closeButton = close
    }

    private weak var closeButton: NSButton?

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        playerView.frame = bounds
        closeButton?.frame = CGRect(x: bounds.maxX - 26, y: 4, width: 22, height: 22)
    }

    func play() { playerView.player?.play() }

    func stop() {
        playerView.player?.pause()
        playerView.player = nil
    }

    @objc private func closeTapped() {
        onClose?()
    }
}

extension CanvasView {
    // MARK: - Audio and video

    /// Plays an audio or video item in place on the board.
    func playMedia(_ item: BoardItem) {
        let kind = AttachmentKind.of(item)
        guard kind == .video || kind == .audio, let url = AttachmentFiles.url(for: item) else {
            NSSound.beep()
            return
        }
        stopMedia(item.id)
        let container = MediaPlayerContainer(url: url, isVideo: kind == .video)
        let id = item.id
        container.onClose = { [weak self] in self?.stopMedia(id) }
        addSubview(container)
        mediaPlayers[id] = container
        positionMediaOverlays()
        container.play()
    }

    func stopMedia(_ id: UUID) {
        guard let view = mediaPlayers.removeValue(forKey: id) else { return }
        (view as? MediaPlayerContainer)?.stop()
        view.removeFromSuperview()
    }

    func stopAllMedia() {
        for id in Array(mediaPlayers.keys) { stopMedia(id) }
    }

    /// Keeps players and GIF views over their items as the board moves. Called before each draw.
    func positionMediaOverlays() {
        let lookup = editor.lookup
        for (id, view) in mediaPlayers {
            guard let item = lookup[id] else {
                stopMedia(id)
                continue
            }
            var rect = viewRect(item.frame)
            if AttachmentKind.of(item) == .audio {
                rect = CGRect(x: rect.minX, y: rect.midY - 24, width: max(rect.width, 220), height: 48)
            }
            view.frame = rect.integral
        }
        updateGIFViews(lookup: lookup)
    }

    /// Animated GIFs play when they're big enough on screen, like Freeform.
    private func updateGIFViews(lookup: [UUID: BoardItem]) {
        var wanted: [UUID: CGRect] = [:]
        let visible = editor.visibleBoardRect
        for item in editor.board.items where item.kind == .image {
            guard wanted.count < 16, let data = item.imageData, MediaImport.isGIF(data),
                  item.rotation == 0, item.maskShape == nil, item.imageCrop == nil, item.opacity >= 1,
                  item.id != editingItemID,
                  item.frame.intersects(visible) else { continue }
            let rect = viewRect(item.frame)
            guard rect.width >= 60, rect.height >= 60 else { continue }
            wanted[item.id] = rect
        }
        for (id, view) in gifViews where wanted[id] == nil {
            view.removeFromSuperview()
            gifViews[id] = nil
        }
        for (id, rect) in wanted {
            let fraction: CGFloat = lookup[id]?.cornerRadius ?? 0
            let radius: CGFloat = min(1, fraction) * min(rect.width, rect.height) / 2
            if let view = gifViews[id] {
                view.frame = rect
                view.layer?.cornerRadius = radius
                continue
            }
            guard let data = lookup[id]?.imageData, let image = NSImage(data: data) else { continue }
            let view = PassThroughImageView(frame: rect)
            view.image = image
            view.imageScaling = .scaleAxesIndependently
            view.animates = true
            view.isEditable = false
            view.wantsLayer = true
            view.layer?.cornerRadius = radius
            view.layer?.masksToBounds = true
            addSubview(view, positioned: .below, relativeTo: subviews.first)
            gifViews[id] = view
        }
    }

    // MARK: - 3D models

    func beginSpinning(_ id: UUID) {
        endTextEditing()
        spinModelID = id
        editor.selection = [id]
        needsDisplay = true
    }

    func endSpinning() {
        guard spinModelID != nil else { return }
        spinModelID = nil
        needsDisplay = true
    }

    /// Mouse down while turning a model: a drag on the model turns it; a click elsewhere stops.
    func spinMouseDown(at bp: CGPoint) -> Bool {
        guard let id = spinModelID, let item = editor.item(id) else {
            endSpinning()
            return false
        }
        let local = bp.rotated(by: -item.rotation, around: item.center)
        guard item.frame.contains(local) else {
            endSpinning()
            return false
        }
        editor.beginInteraction()
        let angles = item.modelAngles ?? AttachmentPreviews.defaultModelAngles
        dragMode = .spinModel(id: id, start: viewPoint(bp), startAngles: angles)
        return true
    }

    func spinDragged(id: UUID, start: CGPoint, startAngles: CGPoint, to vp: CGPoint) {
        let yaw: CGFloat = startAngles.x + (vp.x - start.x) * 0.012
        var pitch: CGFloat = startAngles.y + (vp.y - start.y) * 0.012
        pitch = max(-1.5, min(1.5, pitch))
        let angles = CGPoint(x: yaw, y: pitch)
        editor.liveUpdate { items in
            guard let k = items.firstIndex(where: { $0.id == id }) else { return }
            items[k].modelAngles = angles
        }
    }

    /// The outline and a short hint over a model being turned.
    func drawSpinHint(in ctx: CGContext) {
        guard let id = spinModelID else { return }
        guard editor.selection == [id], let item = editor.item(id) else {
            spinModelID = nil
            return
        }
        let corners = item.frame.rotatedCorners(item.rotation).map { viewPoint($0) }
        ctx.saveGState()
        ctx.setStrokeColor(Self.selectionBlue.cgColor)
        ctx.setLineWidth(1.5)
        ctx.setLineDash(phase: 0, lengths: [5, 4])
        ctx.addLines(between: corners)
        ctx.closePath()
        ctx.strokePath()
        ctx.restoreGState()
        let top = viewRect(item.frame.rotatedBounds(item.rotation))
        let saved = lastMouseViewPoint
        let previous = dragHUD
        dragHUD = "Drag to turn · Esc when done"
        lastMouseViewPoint = CGPoint(x: top.minX - 18, y: top.minY - 46)
        drawDragHUD(in: ctx)
        dragHUD = previous
        lastMouseViewPoint = saved
    }

    // MARK: - Branching a connection

    /// Option-drag a line that starts on an item to pull out a new line from the same spot.
    func startBranch(from line: BoardItem, at bp: CGPoint) -> Bool {
        guard let data = line.connector, data.start.isAttached, !line.locked else { return false }
        editor.beginInteraction()
        var branch = BoardItem.connector(from: data.start, to: .free(bp), style: data.style, endHead: data.endHead)
        branch.connector?.startHead = data.startHead
        branch.stroke = line.stroke
        branch.strokeWidth = line.strokeWidth
        branch.dashed = line.dashed
        branch.dotted = line.dotted
        editor.liveUpdate { $0.append(branch) }
        editor.selection = [branch.id]
        dragMode = .connectorEnd(id: branch.id, isStart: false, isNew: true)
        dragActionName = "Add Connection"
        return true
    }

    // MARK: - Links in text

    /// ⌘-click on a web address in an item's text opens it.
    func openLinkInText(of item: BoardItem, at bp: CGPoint) -> Bool {
        guard item.hasText, !item.isConnector else { return false }
        let links = TextLayout.links(in: item.text)
        guard !links.isEmpty, let index = TextLayout.characterIndex(at: bp, in: item),
              let url = links.first(where: { NSLocationInRange(index, $0.range) })?.url else { return false }
        NSWorkspace.shared.open(url)
        return true
    }
}
