import AppKit

/// The menu bar item: open the panel, start over, settings, setup, quit.
@MainActor
final class StatusItemController {
    private let statusItem: NSStatusItem
    private let openItem: StatusMenuItem
    private let textlessItem: StatusMenuItem

    init(hotKeyName: String,
         isTextless: Bool,
         onShowPanel: @escaping () -> Void,
         onToggleTextless: @escaping () -> Void,
         onNewConversation: @escaping () -> Void,
         onSettings: @escaping () -> Void,
         onSetup: @escaping () -> Void,
         onQuit: @escaping () -> Void) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = Bundle.main.path(forResource: "MenuBarIcon", ofType: "png")
                .flatMap(NSImage.init(contentsOfFile:))
            image?.size = NSSize(width: 18, height: 18)
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Freefall"
        }

        openItem = StatusMenuItem(title: "Open Freefall", handler: onShowPanel)
        textlessItem = StatusMenuItem(
            title: isTextless ? "Switch to Normal Mode" : "Switch to Textless Mode",
            handler: onToggleTextless
        )
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.showsStateColumn = false
        menu.addItem(openItem)
        menu.addItem(textlessItem)
        menu.addItem(StatusMenuItem(title: "New Conversation", handler: onNewConversation))
        menu.addItem(.separator())
        menu.addItem(StatusMenuItem(title: "Settings…", keyEquivalent: ",", handler: onSettings))
        menu.addItem(StatusMenuItem(title: "Setup & Permissions…", handler: onSetup))
        menu.addItem(.separator())
        menu.addItem(StatusMenuItem(title: "Quit Freefall", keyEquivalent: "q", handler: onQuit))
        statusItem.menu = menu

        updateHotKeyName(hotKeyName)
    }

    func updateTextless(_ isTextless: Bool) {
        textlessItem.title = isTextless ? "Switch to Normal Mode" : "Switch to Textless Mode"
    }

    /// Shows the current global shortcut next to "Open Freefall".
    func updateHotKeyName(_ name: String) {
        openItem.title = "Open Freefall"
        openItem.attributedTitle = nil
        if name.isEmpty {
            openItem.view = nil
        } else if let view = openItem.view as? HotKeyMenuItemView {
            view.shortcutName = name
        } else {
            openItem.view = HotKeyMenuItemView(item: openItem, shortcutName: name)
        }
    }
}

/// Draws the modifier-only shortcut in the same right column and color as native menu shortcuts.
/// AppKit cannot represent a lone Right Option key as an NSMenuItem key equivalent.
@MainActor
private final class HotKeyMenuItemView: NSView {
    private weak var item: NSMenuItem?
    var shortcutName: String { didSet { needsDisplay = true } }
    private var hovered = false { didSet { needsDisplay = true } }

    init(item: NSMenuItem, shortcutName: String) {
        self.item = item
        self.shortcutName = shortcutName
        super.init(frame: NSRect(x: 0, y: 0, width: 250, height: 24))
        autoresizingMask = [.width]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func mouseDown(with event: NSEvent) { hovered = true }

    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)),
              let item, let menu = item.menu else { return }
        menu.cancelTracking()
        menu.performActionForItem(at: menu.index(of: item))
    }

    override func draw(_ dirtyRect: NSRect) {
        if hovered || item?.isHighlighted == true {
            NSColor.selectedContentBackgroundColor.setFill()
            bounds.fill()
        }
        let font = NSFont.menuFont(ofSize: 0)
        let titleAttributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: hovered ? NSColor.selectedMenuItemTextColor : NSColor.labelColor,
        ]
        let shortcutAttributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: hovered ? NSColor.selectedMenuItemTextColor : NSColor.tertiaryLabelColor,
        ]
        let title = "Open Freefall" as NSString
        let shortcut = shortcutName as NSString
        let titleSize = title.size(withAttributes: titleAttributes)
        let shortcutSize = shortcut.size(withAttributes: shortcutAttributes)
        title.draw(at: NSPoint(x: 16, y: (bounds.height - titleSize.height) / 2), withAttributes: titleAttributes)
        shortcut.draw(at: NSPoint(x: bounds.maxX - shortcutSize.width - 18, y: (bounds.height - shortcutSize.height) / 2),
                      withAttributes: shortcutAttributes)
    }
}

/// A menu item that runs a closure.
private final class StatusMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, keyEquivalent: String = "", handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: keyEquivalent)
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    @objc private func run() {
        handler()
    }
}
