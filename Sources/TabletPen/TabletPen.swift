import AppKit

@main
struct TabletPen {
    static func main() {
        // Start restoring the notebook while AppKit initializes.
        let delegate = AppDelegate()
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}
