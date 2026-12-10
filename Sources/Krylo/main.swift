import AppKit

// Top-level code runs on the main thread; make that explicit for the compiler.
MainActor.assumeIsolated {
    // Before anything opens a file or reads a preference under the new name.
    Migration.run()
    // Pinned now: the bundle has just picked its tables by this choice, and
    // Settings compares against it to offer a restart.
    _ = InterfaceLanguage.launched
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    // Keep the delegate alive for the lifetime of the process.
    objc_setAssociatedObject(app, "cyclop.delegate", delegate, .OBJC_ASSOCIATION_RETAIN)
    app.run()
}
