import AppKit
import SwiftUI

/// Crop a picture (double-click it, or Format > Image > Crop…): drag the box to move it,
/// drag its corners to resize it. The rest of the picture stays in the board file, so a crop
/// can be changed or reset later.
struct ImageCropView: View {
    @ObservedObject var editor: BoardEditor
    let itemID: UUID
    /// The visible part, in fractions of the whole picture (0...1).
    @State private var crop = CGRect(x: 0, y: 0, width: 1, height: 1)
    @State private var dragStart: CGRect?
    @State private var loaded = false

    private let area = CGSize(width: 560, height: 400)

    private var image: NSImage? {
        guard let item = editor.item(itemID) else { return nil }
        return ImageCache.shared.image(for: item)
    }

    /// Where the whole picture sits in the view.
    private func imageRect(for image: NSImage) -> CGRect {
        let size = image.size
        let scale: CGFloat = min(area.width / max(size.width, 1), area.height / max(size.height, 1))
        let w: CGFloat = size.width * scale
        let h: CGFloat = size.height * scale
        return CGRect(x: (area.width - w) / 2, y: (area.height - h) / 2, width: w, height: h)
    }

    var body: some View {
        VStack(spacing: 12) {
            Text("Crop").font(.headline)
            if let image {
                let box = imageRect(for: image)
                let cropBox = CGRect(x: box.minX + crop.minX * box.width, y: box.minY + crop.minY * box.height,
                                     width: crop.width * box.width, height: crop.height * box.height)
                ZStack(alignment: .topLeading) {
                    Image(nsImage: image)
                        .resizable()
                        .frame(width: box.width, height: box.height)
                        .offset(x: box.minX, y: box.minY)
                    CropShade(hole: cropBox)
                        .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                        .allowsHitTesting(false)
                    Rectangle()
                        .stroke(Color.white, lineWidth: 1.5)
                        .frame(width: cropBox.width, height: cropBox.height)
                        .offset(x: cropBox.minX, y: cropBox.minY)
                        .contentShape(Rectangle())
                        .gesture(moveGesture(box: box))
                    ForEach(0..<4, id: \.self) { corner in
                        let point = cornerPoint(corner, in: cropBox)
                        Circle()
                            .fill(Color.white)
                            .overlay(Circle().stroke(Color.accentColor, lineWidth: 2))
                            .frame(width: 14, height: 14)
                            .offset(x: point.x - 7, y: point.y - 7)
                            .gesture(cornerGesture(corner, box: box))
                    }
                }
                .frame(width: area.width, height: area.height, alignment: .topLeading)
                .clipped()
                .background(Color.black.opacity(0.2))
            } else {
                Text("This picture can't be shown.")
                    .frame(width: area.width, height: area.height)
            }
            HStack {
                Button("Reset") { crop = CGRect(x: 0, y: 0, width: 1, height: 1) }
                Spacer()
                Button("Cancel", role: .cancel) { editor.cropItemID = nil }
                    .keyboardShortcut(.cancelAction)
                Button("Done") {
                    editor.applyCrop(crop, to: itemID)
                    editor.cropItemID = nil
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let current = editor.item(itemID)?.imageCrop { crop = current }
        }
    }

    private func cornerPoint(_ corner: Int, in rect: CGRect) -> CGPoint {
        switch corner {
        case 0: return CGPoint(x: rect.minX, y: rect.minY)
        case 1: return CGPoint(x: rect.maxX, y: rect.minY)
        case 2: return CGPoint(x: rect.maxX, y: rect.maxY)
        default: return CGPoint(x: rect.minX, y: rect.maxY)
        }
    }

    private func moveGesture(box: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                let start = dragStart ?? crop
                if dragStart == nil { dragStart = crop }
                var moved = start
                moved.origin.x = start.minX + value.translation.width / max(box.width, 1)
                moved.origin.y = start.minY + value.translation.height / max(box.height, 1)
                moved.origin.x = min(max(0, moved.origin.x), 1 - moved.width)
                moved.origin.y = min(max(0, moved.origin.y), 1 - moved.height)
                crop = moved
            }
            .onEnded { _ in dragStart = nil }
    }

    private func cornerGesture(_ corner: Int, box: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let start = dragStart ?? crop
                if dragStart == nil { dragStart = crop }
                let dx: CGFloat = value.translation.width / max(box.width, 1)
                let dy: CGFloat = value.translation.height / max(box.height, 1)
                var minX = start.minX, minY = start.minY, maxX = start.maxX, maxY = start.maxY
                let smallest: CGFloat = 0.05
                if corner == 0 || corner == 3 { minX = min(max(0, start.minX + dx), maxX - smallest) }
                if corner == 1 || corner == 2 { maxX = max(min(1, start.maxX + dx), minX + smallest) }
                if corner == 0 || corner == 1 { minY = min(max(0, start.minY + dy), maxY - smallest) }
                if corner == 2 || corner == 3 { maxY = max(min(1, start.maxY + dy), minY + smallest) }
                crop = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            }
            .onEnded { _ in dragStart = nil }
    }
}

/// The dark area around the crop box.
private struct CropShade: Shape {
    var hole: CGRect

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addRect(hole)
        return path
    }
}

extension BoardEditor {
    /// Shows only part of a picture. The frame keeps its width and takes the crop's proportions.
    func applyCrop(_ crop: CGRect, to id: UUID) {
        guard let item = item(id), item.kind == .image, let image = ImageCache.shared.image(for: item) else { return }
        let full = CGRect(x: 0, y: 0, width: 1, height: 1)
        let clean: CGRect = crop.intersection(full)
        let isWhole: Bool = clean.width > 0.999 && clean.height > 0.999
        let pixelW: CGFloat = image.size.width * clean.width
        let pixelH: CGFloat = image.size.height * clean.height
        let ratio: CGFloat = pixelH / max(pixelW, 1)
        modify(isWhole ? "Reset Crop" : "Crop") { items in
            guard let k = items.firstIndex(where: { $0.id == id }) else { return }
            items[k].imageCrop = isWhole ? nil : clean
            let width = items[k].frame.width
            items[k].frame = CGRect(center: items[k].frame.center, size: CGSize(width: width, height: width * ratio))
        }
    }
}
