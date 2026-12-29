import AppKit

// `MacDict --dump-menus` prints the menu bar (titles, shortcuts, actions) and exits.
// Otherwise the app runs (AppKit lifecycle, SwiftUI views).
let arguments = CommandLine.arguments
if arguments.contains("--dump-menus") {
    MainActor.assumeIsolated { print(MainMenu.describe(MainMenu.build())) }
} else {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
