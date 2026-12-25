import AppKit
import SwiftUI

/// The small floating bar under a selected line: line style (color, width,
/// dashes), line ends, and straight, curved or right-angle.
struct ConnectorPillView: View {
    @ObservedObject var editor: BoardEditor
    @State private var showStyle = false
    @State private var showEnds = false
    @State private var showConnection = false

    private var connector: BoardItem? {
        guard editor.selection.count == 1, let id = editor.selection.first,
              let item = editor.item(id), item.isConnector else { return nil }
        return item
    }

    var body: some View {
        HStack(spacing: 2) {
            pillButton(systemImage: "pencil.tip", help: "Line style", active: showStyle) { showStyle.toggle() }
                .popover(isPresented: $showStyle, arrowEdge: .top) { stylePopover }
            pillButton(systemImage: "arrow.up.right", help: "Line ends", active: showEnds) { showEnds.toggle() }
                .popover(isPresented: $showEnds, arrowEdge: .top) { endsPopover }
            pillButton(systemImage: "point.topleft.down.to.point.bottomright.curvepath", help: "Connection style",
                       active: showConnection) { showConnection.toggle() }
                .popover(isPresented: $showConnection, arrowEdge: .top) { connectionPopover }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.15)))
        .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
        .fixedSize()
    }

    private func pillButton(systemImage: String, help: String, active: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(width: 28, height: 24)
                .background(active ? Color.primary.opacity(0.12) : Color.clear, in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    static func symbol(for style: ConnectorStyle) -> String {
        switch style {
        case .straight: return "line.diagonal"
        case .curved: return "point.topleft.down.curvedto.point.bottomright.up"
        case .elbow: return "arrow.turn.down.right"
        }
    }

    // MARK: Popovers

    private var stylePopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Line", selection: Binding(
                get: { connector.map(LinePattern.of) ?? .solid },
                set: { (pattern: LinePattern) in
                    editor.modifySelected("Change Line") { item in
                        if item.isConnector {
                            item.dashed = pattern == .dashed
                            item.dotted = pattern == .dotted
                        }
                    }
                })) {
                ForEach([LinePattern.solid, .dashed, .dotted]) { pattern in
                    Image(systemName: pattern.symbolName).help(pattern.title).tag(pattern)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Stepper(value: Binding(
                get: { connector?.strokeWidth ?? 2 },
                set: { (width: CGFloat) in
                    editor.modifySelected("Change Width", coalesceKey: "lineWidth") { item in
                        if item.isConnector { item.strokeWidth = width }
                    }
                }), in: 1...20, step: 1) {
                Label("\(Int(connector?.strokeWidth ?? 2)) pt", systemImage: "line.3.horizontal")
            }
            ColorChooser(current: connector?.stroke ?? Palette.defaultLine, colors: Palette.textColors) { color, coalesce in
                editor.modifySelected("Change Line Color", coalesceKey: coalesce ? "lineColor" : nil) { item in
                    if item.isConnector { item.stroke = color }
                }
            }
        }
        .padding(12)
        .frame(width: 250)
    }

    private var endsPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Line Ends").font(.headline)
            HStack(spacing: 8) {
                endPicker(\.startHead, atStart: true)
                endPicker(\.endHead, atStart: false)
            }
        }
        .padding(12)
    }

    private var connectionPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Connection Style").font(.headline)
            Picker("Connection Style", selection: Binding(
                get: { connector?.connector?.style ?? .straight },
                set: { (style: ConnectorStyle) in setConnector(\.style, style, name: "Change Line Type") })) {
                ForEach([ConnectorStyle.straight, .elbow, .curved], id: \.self) { style in
                    Image(systemName: Self.symbol(for: style)).help(style.title).tag(style)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 200)
        }
        .padding(12)
    }

    private func endPicker(_ keyPath: WritableKeyPath<ConnectorData, ArrowHead>, atStart: Bool) -> some View {
        Picker(atStart ? "Start" : "End", selection: Binding(
            get: { connector?.connector?[keyPath: keyPath] ?? .none },
            set: { value in setConnector(keyPath, value, name: "Change Line End") })) {
            ForEach(ArrowHead.allCases, id: \.self) { head in
                Label {
                    Text(head.title)
                } icon: {
                    Image(nsImage: Self.endImage(head, atStart: atStart))
                }
                .tag(head)
            }
        }
        .labelsHidden()
        .fixedSize()
        .help(atStart ? "Start of the line" : "End of the line")
    }

    private func setConnector<T>(_ keyPath: WritableKeyPath<ConnectorData, T>, _ value: T, name: String) {
        editor.modifySelected(name) { item in
            item.connector?[keyPath: keyPath] = value
        }
    }

    /// A short line with the given end, pointing left for the start and right for the end.
    static func endImage(_ head: ArrowHead, atStart: Bool) -> NSImage {
        let size = NSSize(width: 44, height: 14)
        let image = NSImage(size: size, flipped: false) { bounds in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let y: CGFloat = bounds.midY
            let tipX: CGFloat = atStart ? bounds.minX + 2 : bounds.maxX - 2
            let otherX: CGFloat = atStart ? bounds.maxX - 2 : bounds.minX + 2
            let direction: CGFloat = atStart ? -1 : 1
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.setLineWidth(1.5)
            ctx.move(to: CGPoint(x: otherX, y: y))
            ctx.addLine(to: CGPoint(x: tipX, y: y))
            ctx.strokePath()
            let back: CGFloat = tipX - direction * 7
            switch head {
            case .none:
                break
            case .arrow:
                ctx.move(to: CGPoint(x: back, y: y + 4))
                ctx.addLine(to: CGPoint(x: tipX, y: y))
                ctx.addLine(to: CGPoint(x: back, y: y - 4))
                ctx.strokePath()
            case .triangle:
                ctx.move(to: CGPoint(x: back, y: y + 4))
                ctx.addLine(to: CGPoint(x: tipX, y: y))
                ctx.addLine(to: CGPoint(x: back, y: y - 4))
                ctx.closePath()
                ctx.fillPath()
            case .circle:
                let center = CGPoint(x: tipX - direction * 3, y: y)
                ctx.fillEllipse(in: CGRect(center: center, size: CGSize(width: 7, height: 7)))
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
