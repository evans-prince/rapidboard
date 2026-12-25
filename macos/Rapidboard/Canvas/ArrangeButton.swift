import AppKit
import SwiftUI

/// The small round button under a multiple selection. It opens Align, Distribute and Group.
struct ArrangeButtonView: View {
    @ObservedObject var editor: BoardEditor
    @State private var showing = false

    /// Like Freeform's small pill under a group or multiple selection: the arrange button and a lock.
    var body: some View {
        HStack(spacing: 2) {
            Button {
                showing.toggle()
            } label: {
                Image(systemName: "rectangle.3.group")
                    .frame(width: 30, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(editor.selectionIsOneGroup ? "Ungroup" : "Align, distribute and group")
            .popover(isPresented: $showing, arrowEdge: .bottom) {
                if editor.selectionIsOneGroup {
                    groupPanel
                } else {
                    panel
                }
            }
            Button {
                editor.toggleLock()
            } label: {
                Image(systemName: editor.selectionIsLocked ? "lock.fill" : "lock")
                    .frame(width: 26, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(editor.selectionIsLocked ? "Unlock" : "Lock")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.15)))
        .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
        .padding(6)
        .fixedSize()
    }

    /// A selected group offers just Ungroup, as in Freeform.
    private var groupPanel: some View {
        Button {
            showing = false
            editor.ungroupSelection()
        } label: {
            Text("Ungroup")
                .frame(minWidth: 200)
                .padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .help("Ungroup objects")
        .padding(12)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Align").font(.headline)
            HStack(spacing: 4) {
                tool("align.horizontal.left", "Align left edges", enabled: editor.canAlign) { editor.align(.left) }
                tool("align.horizontal.center", "Align centers", enabled: editor.canAlign) { editor.align(.centerX) }
                tool("align.horizontal.right", "Align right edges", enabled: editor.canAlign) { editor.align(.right) }
                Divider().frame(height: 18)
                tool("align.vertical.top", "Align top edges", enabled: editor.canAlign) { editor.align(.top) }
                tool("align.vertical.center", "Align middles", enabled: editor.canAlign) { editor.align(.centerY) }
                tool("align.vertical.bottom", "Align bottom edges", enabled: editor.canAlign) { editor.align(.bottom) }
            }
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Distribute").font(.headline)
                    HStack(spacing: 4) {
                        tool("arrow.left.and.right", "Space evenly across", enabled: editor.canDistribute) {
                            editor.distribute(horizontally: true)
                        }
                        tool("arrow.up.and.down", "Space evenly down", enabled: editor.canDistribute) {
                            editor.distribute(horizontally: false)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Group").font(.headline)
                    HStack(spacing: 4) {
                        tool("square.on.square", "Group", enabled: editor.canGroup) { editor.groupSelection() }
                        tool("square.on.square.dashed", "Ungroup", enabled: editor.canUngroup) { editor.ungroupSelection() }
                    }
                }
            }
            if editor.canCombineShapes {
                Text("Combine Shapes").font(.headline)
                HStack(spacing: 4) {
                    ForEach(ShapeOperation.allCases) { operation in
                        Button(operation.title) { editor.combineShapes(operation) }
                            .controlSize(.small)
                    }
                }
            }
        }
        .padding(12)
    }

    private func tool(_ symbol: String, _ help: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 34, height: 28)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .help(help)
    }
}
