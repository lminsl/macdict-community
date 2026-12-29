import AppKit

/// The standard Mac menu bar. App-specific items have no target, so they travel the responder
/// chain to the app delegate (AppDelegate); Edit items reach the search field or the entry web view.
@MainActor
enum MainMenu {
    static func build() -> NSMenu {
        let bar = NSMenu(title: "Main Menu")
        let name = "MacDict"

        let app = submenu(bar, name)
        app.addItem(item("About \(name)", #selector(AppDelegate.showAbout(_:))))
        app.addItem(.separator())
        app.addItem(item("Settings…", #selector(AppDelegate.showSettings(_:)), ","))
        app.addItem(.separator())
        let services = NSMenu(title: "Services")
        let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        servicesItem.submenu = services
        app.addItem(servicesItem)
        NSApp?.servicesMenu = services
        app.addItem(.separator())
        app.addItem(item("Hide \(name)", #selector(NSApplication.hide(_:)), "h"))
        app.addItem(item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]))
        app.addItem(item("Show All", #selector(NSApplication.unhideAllApplications(_:))))
        app.addItem(.separator())
        app.addItem(item("Quit \(name)", #selector(NSApplication.terminate(_:)), "q"))

        let file = submenu(bar, "File")
        file.addItem(item("Close Window", #selector(NSWindow.performClose(_:)), "w"))

        let edit = submenu(bar, "Edit")
        edit.addItem(item("Undo", Selector(("undo:")), "z"))
        edit.addItem(item("Redo", Selector(("redo:")), "z", [.command, .shift]))
        edit.addItem(.separator())
        edit.addItem(item("Cut", #selector(NSText.cut(_:)), "x"))
        edit.addItem(item("Copy", #selector(NSText.copy(_:)), "c"))
        edit.addItem(item("Paste", #selector(NSText.paste(_:)), "v"))
        edit.addItem(item("Paste and Match Style", #selector(NSTextView.pasteAsPlainText(_:)), "v", [.command, .option, .shift]))
        edit.addItem(item("Delete", #selector(NSText.delete(_:))))
        edit.addItem(item("Select All", #selector(NSText.selectAll(_:)), "a"))
        edit.addItem(.separator())
        let findItem = NSMenuItem(title: "Find", action: nil, keyEquivalent: "")
        let find = NSMenu(title: "Find")
        find.addItem(item("Look Up…", #selector(AppDelegate.lookUp(_:)), "f"))
        findItem.submenu = find
        edit.addItem(findItem)

        let view = submenu(bar, "View")
        view.addItem(item("Compare Mode", #selector(AppDelegate.toggleCompare(_:)), "\\"))
        view.addItem(.separator())
        view.addItem(item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]))

        let go = submenu(bar, "Go")
        go.addItem(item("Back", #selector(AppDelegate.goBack(_:)), "["))
        go.addItem(item("Forward", #selector(AppDelegate.goForward(_:)), "]"))
        go.addItem(.separator())
        go.addItem(item("History", #selector(AppDelegate.showHistory(_:)), "y"))
        go.addItem(.separator())
        go.addItem(item("Look Up…", #selector(AppDelegate.lookUp(_:)), "l"))
        // The ⌘K hint shown inside the search field.
        go.addItem(item("Search Field", #selector(AppDelegate.lookUp(_:)), "k"))

        let window = submenu(bar, "Window")
        window.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"))
        window.addItem(item("Zoom", #selector(NSWindow.performZoom(_:))))
        window.addItem(.separator())
        window.addItem(item(name, #selector(AppDelegate.showMainWindow(_:)), "0"))
        window.addItem(.separator())
        window.addItem(item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))))
        NSApp?.windowsMenu = window

        let help = submenu(bar, "Help")
        help.addItem(item("\(name) Help", #selector(AppDelegate.showHelp(_:)), "?"))
        NSApp?.helpMenu = help

        return bar
    }

    private static func submenu(_ bar: NSMenu, _ title: String) -> NSMenu {
        let menu = NSMenu(title: title)
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        holder.submenu = menu
        bar.addItem(holder)
        return menu
    }

    private static func item(_ title: String, _ action: Selector, _ key: String = "",
                             _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = key.isEmpty ? [] : modifiers
        return item
    }

    /// Text form of the menu bar (`MacDict --dump-menus`), for checks without touching the screen.
    static func describe(_ menu: NSMenu, depth: Int = 0) -> String {
        var lines: [String] = []
        for item in menu.items {
            let pad = String(repeating: "  ", count: depth)
            if item.isSeparatorItem { lines.append(pad + "—"); continue }
            var line = pad + item.title
            if !item.keyEquivalent.isEmpty {
                let m = item.keyEquivalentModifierMask
                let mods = (m.contains(.control) ? "⌃" : "") + (m.contains(.option) ? "⌥" : "")
                    + (m.contains(.shift) ? "⇧" : "") + (m.contains(.command) ? "⌘" : "")
                line += "  [\(mods)\(item.keyEquivalent.uppercased())]"
            }
            if let action = item.action { line += "  → \(NSStringFromSelector(action))" }
            lines.append(line)
            if let sub = item.submenu { lines.append(describe(sub, depth: depth + 1)) }
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
