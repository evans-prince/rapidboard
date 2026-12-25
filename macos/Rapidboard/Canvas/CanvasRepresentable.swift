import SwiftUI

/// Hosts the AppKit canvas in SwiftUI.
struct CanvasRepresentable: NSViewRepresentable {
    let editor: BoardEditor

    func makeNSView(context: Context) -> CanvasView {
        let view = CanvasView(editor: editor)
        editor.canvas = view
        return view
    }

    func updateNSView(_ nsView: CanvasView, context: Context) {
        if editor.canvas !== nsView {
            editor.canvas = nsView
        }
    }
}
