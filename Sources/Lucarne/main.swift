import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    // Pas d'icône dans le Dock ni de barre de menus : l'app vit dans l'encoche.
    app.setActivationPolicy(.accessory)
    app.run()
}
