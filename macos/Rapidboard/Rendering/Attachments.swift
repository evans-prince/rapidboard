import AppKit
import AVFoundation
import Metal
import ModelIO
import SceneKit
import SceneKit.ModelIO
import UniformTypeIdentifiers

/// What an attached file is, for showing it on the board.
enum AttachmentKind {
    case video, audio, model, other

    static let modelExtensions: Set<String> = ["usdz", "usd", "usda", "usdc", "obj", "scn", "dae", "abc", "ply", "stl"]

    static func of(_ item: BoardItem) -> AttachmentKind {
        guard item.kind == .file else { return .other }
        return of(fileName: item.fileName ?? "")
    }

    static func of(fileName: String) -> AttachmentKind {
        let ext = (fileName as NSString).pathExtension.lowercased()
        if modelExtensions.contains(ext) { return .model }
        guard let type = UTType(filenameExtension: ext) else { return .other }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .audio) { return .audio }
        return .other
    }
}

/// Attached files written out to temporary files, for players and 3D loaders that need a URL.
enum AttachmentFiles {
    private static let lock = NSLock()

    static func url(for item: BoardItem) -> URL? {
        guard let data = item.pdfData else { return nil }
        let name = item.fileName ?? "File"
        let ext = (name as NSString).pathExtension
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("RapidboardMedia", isDirectory: true)
        let base = item.id.uuidString + "-" + String(data.count)
        let url = folder.appendingPathComponent(ext.isEmpty ? base : base + "." + ext)
        lock.lock()
        defer { lock.unlock() }
        if FileManager.default.fileExists(atPath: url.path) { return url }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}

/// Still frames of videos and pictures of 3D models, cached.
final class AttachmentPreviews {
    static let shared = AttachmentPreviews()

    private let posters = NSCache<NSString, NSImage>()
    private let modelImages = NSCache<NSString, NSImage>()
    private var models: [String: PreparedModel] = [:]
    private var failed = Set<String>()
    private let lock = NSLock()

    private init() {
        posters.countLimit = 60
        modelImages.countLimit = 60
    }

    // MARK: Video

    /// A frame from early in the video.
    func poster(for item: BoardItem) -> NSImage? {
        guard let data = item.pdfData else { return nil }
        let key = "\(item.id.uuidString)-\(data.count)" as NSString
        if let cached = posters.object(forKey: key) { return cached }
        guard let url = AttachmentFiles.url(for: item) else { return nil }
        let image = Self.makePoster(url: url)
        if let image { posters.setObject(image, forKey: key) }
        return image
    }

    static func makePoster(url: URL) -> NSImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        let time = CMTime(seconds: 0.5, preferredTimescale: 600)
        var frame: CGImage? = try? generator.copyCGImage(at: time, actualTime: nil)
        if frame == nil {
            frame = try? generator.copyCGImage(at: .zero, actualTime: nil)
        }
        guard let cgImage = frame else { return nil }
        return NSImage(cgImage: cgImage, size: CGSize(width: cgImage.width, height: cgImage.height))
    }

    // MARK: 3D models

    private final class PreparedModel {
        let renderer: SCNRenderer
        let turn: SCNNode

        init(renderer: SCNRenderer, turn: SCNNode) {
            self.renderer = renderer
            self.turn = turn
        }
    }

    static let defaultModelAngles = CGPoint(x: -0.6, y: 0.3)

    /// A picture of the model turned to the item's angles, at about `pixels` wide.
    func modelImage(for item: BoardItem, pixels: CGFloat) -> NSImage? {
        guard let data = item.pdfData else { return nil }
        let angles = item.modelAngles ?? Self.defaultModelAngles
        let width: CGFloat = min(1400, max(64, (pixels / 64).rounded(.up) * 64))
        let aspect: CGFloat = item.frame.height / max(item.frame.width, 1)
        let height: CGFloat = max(64, (width * aspect).rounded())
        let ax = Int((angles.x * 100).rounded()), ay = Int((angles.y * 100).rounded())
        let modelKey = "\(item.id.uuidString)-\(data.count)"
        let key = "\(modelKey)-\(ax)-\(ay)-\(Int(width))x\(Int(height))" as NSString
        if let cached = modelImages.object(forKey: key) { return cached }

        lock.lock()
        defer { lock.unlock() }
        if failed.contains(modelKey) { return nil }
        var prepared = models[modelKey]
        if prepared == nil {
            prepared = Self.prepare(item: item)
            if prepared == nil {
                failed.insert(modelKey)
                return nil
            }
            if models.count > 8 { models.removeAll() }
            models[modelKey] = prepared
        }
        guard let model = prepared else { return nil }
        model.turn.eulerAngles = SCNVector3(CGFloat(angles.y), CGFloat(angles.x), 0)
        let image = model.renderer.snapshot(atTime: 0, with: CGSize(width: width, height: height),
                                            antialiasingMode: .multisampling4X)
        modelImages.setObject(image, forKey: key)
        return image
    }

    private static func loadScene(url: URL) -> SCNScene? {
        if let scene = try? SCNScene(url: url, options: [.checkConsistency: false]) {
            return scene
        }
        let asset = MDLAsset(url: url)
        guard asset.count > 0 else { return nil }
        return SCNScene(mdlAsset: asset)
    }

    private static func prepare(item: BoardItem) -> PreparedModel? {
        guard let url = AttachmentFiles.url(for: item), let loaded = loadScene(url: url) else { return nil }
        let scene = SCNScene()
        scene.background.contents = NSColor.clear
        let model = SCNNode()
        for child in loaded.rootNode.childNodes {
            model.addChildNode(child.clone())
        }
        let (minBox, maxBox) = model.boundingBox
        let center = SCNVector3((minBox.x + maxBox.x) / 2, (minBox.y + maxBox.y) / 2, (minBox.z + maxBox.z) / 2)
        let dx = maxBox.x - minBox.x, dy = maxBox.y - minBox.y, dz = maxBox.z - minBox.z
        let radius: CGFloat = max(0.001, sqrt(dx * dx + dy * dy + dz * dz) / 2)
        model.position = SCNVector3(-center.x, -center.y, -center.z)
        let turn = SCNNode()
        turn.addChildNode(model)
        scene.rootNode.addChildNode(turn)

        let camera = SCNCamera()
        camera.fieldOfView = 35
        camera.zNear = Double(radius) * 0.01
        camera.zFar = Double(radius) * 20
        let cameraNode = SCNNode()
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(0, 0, radius * 3.3)
        scene.rootNode.addChildNode(cameraNode)

        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = scene
        renderer.pointOfView = cameraNode
        renderer.autoenablesDefaultLighting = true
        return PreparedModel(renderer: renderer, turn: turn)
    }
}
