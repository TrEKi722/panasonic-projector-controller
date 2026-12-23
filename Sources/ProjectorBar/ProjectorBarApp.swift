import AppKit
import Combine
import SwiftUI

@main
@MainActor
enum ProjectorBarMain {
    private static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.run()
    }
}

/// Uses NSStatusItem and NSPopover rather than SwiftUI's MenuBarExtra, whose
/// window can stay too tall after its content shrinks.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = ProjectorModel()
    private let popover = NSPopover()
    private var statusItem: NSStatusItem?
    private var iconUpdates: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.editMenu()
        popover.behavior = .transient

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        statusItem = item

        updateIcon()
        // @Published fires just before the change, so read the model on the next turn.
        iconUpdates = model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateIcon() }
    }

    private func updateIcon() {
        let label = "Projector: \(model.statusText)"
        statusItem?.button?.image = NSImage(systemSymbolName: model.icon, accessibilityDescription: label)
        statusItem?.button?.toolTip = label
    }

    @objc private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        guard let button = statusItem?.button else { return }
        // A new panel each time, so it never reopens on an old "Turn off?" question.
        let panel = NSHostingController(rootView: PanelView(model: model))
        panel.sizingOptions = .preferredContentSize
        popover.contentViewController = panel
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        panel.view.window?.makeKey()
    }

    /// Never visible, but the settings fields need it for Cmd-C, Cmd-V and so on.
    private static func editMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let item = NSMenuItem()
        item.submenu = edit
        let menu = NSMenu()
        menu.addItem(item)
        return menu
    }
}
