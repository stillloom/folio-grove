import AppKit
import SwiftUI
import GroveCore

struct WorkspaceActions {
    let navigate: (String) -> Void
    let editCollection: (() -> Void)?
    let toggleInclusion: (() -> Void)?
    let confirmFiling: (() -> Void)?
    let undoLatest: (() -> Void)?
}

extension FocusedValues {
    @Entry var workspaceActions: WorkspaceActions?
}

struct WorkspaceCommands: Commands {
    @FocusedValue(\.workspaceActions) private var actions
    var body: some Commands {
        CommandMenu("Workspace") {
            Button("Overview") { actions?.navigate("Overview") }
                .keyboardShortcut("0")
                .disabled(actions == nil)
            ForEach(Array(["Inbox", "Needs review", "History"].enumerated()), id: \.offset) { index, page in
                Button(page) { actions?.navigate(page) }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
                    .disabled(actions == nil)
            }
            Divider()
            Button("Choose collection…") { actions?.editCollection?() }
                .keyboardShortcut("l")
                .disabled(actions?.editCollection == nil)
            Button("Toggle file selection") { actions?.toggleInclusion?() }
                .keyboardShortcut(.return, modifiers: [.command, .shift])
                .disabled(actions?.toggleInclusion == nil)
            Button("Move selected…") { actions?.confirmFiling?() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(actions?.confirmFiling == nil)
            Button("Undo latest batch") { actions?.undoLatest?() }
                .keyboardShortcut("z", modifiers: [.command, .option])
                .disabled(actions?.undoLatest == nil)
        }
    }
}

@MainActor
final class CollectionMenu: NSObject {
    private let select: (Shelf) -> Void
    init(select: @escaping (Shelf) -> Void) { self.select = select }

    func present(current: Shelf, in view: NSView) {
        let menu = NSMenu(title: "Collection")
        for shelf in Shelf.allCases {
            let item = menu.addItem(withTitle: shelf.rawValue, action: #selector(choose), keyEquivalent: "")
            item.target = self
            item.state = shelf == current ? .on : .off
        }
        withExtendedLifetime(self) {
            _ = menu.popUp(positioning: nil, at: NSPoint(x: view.bounds.minX, y: view.bounds.maxY), in: view)
        }
    }

    @objc private func choose(_ item: NSMenuItem) {
        if let shelf = Shelf(rawValue: item.title) { select(shelf) }
    }
}
