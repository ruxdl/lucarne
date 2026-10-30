import AppKit
import Carbon.HIToolbox

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: NotchController?
    private var welcome: WelcomeWindowController?
    private var terminalHotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // À lire tout de suite : l'événement de lancement n'est valable que maintenant.
        let launchedAtLogin = Self.wasLaunchedAtLogin()

        let controller = NotchController()
        controller.start()
        self.controller = controller
        welcome = WelcomeWindowController(loginItem: controller.loginItem) { [weak controller] in
            controller?.toggleTerminal()
        }
        installMainMenu()

        // Ctrl + ` : on cherche la touche qui produit « ` » dans la disposition
        // actuelle (sur un clavier français, c'est celle à côté de Entrée).
        let keyCode = HotKey.keyCode(producing: "`") ?? UInt32(kVK_ANSI_Grave)
        terminalHotKey = HotKey(keyCode: keyCode, modifiers: UInt32(controlKey)) { [weak controller] in
            controller?.toggleTerminal()
        }

        // Ouverte à la main (Applications, Finder, Spotlight) : on montre la fenêtre de
        // bienvenue. Au démarrage du Mac, ou relancée par le script de build : discrète.
        if !launchedAtLogin && !CommandLine.arguments.contains("--quiet") {
            welcome?.show()
        }
    }

    /// Double-clic sur l'app alors qu'elle tourne déjà : on remontre la fenêtre de bienvenue.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        welcome?.show()
        return true
    }

    private static func wasLaunchedAtLogin() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.eventID == kAEOpenApplication
            && event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    @objc private func showWelcome() {
        welcome?.show()
    }

    /// Menu de l'app (visible quand la fenêtre de bienvenue est au premier plan) et menu
    /// Édition, sans lequel Cmd+C / Cmd+V / Cmd+A ne marchent pas dans le terminal.
    private func installMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let welcomeItem = NSMenuItem(title: "Bienvenue dans \(AppInfo.name)…", action: #selector(showWelcome), keyEquivalent: "")
        welcomeItem.target = self
        appMenu.addItem(welcomeItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Fermer la fenêtre", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quitter \(AppInfo.name)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Édition")
        edit.addItem(withTitle: "Copier", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Coller", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Tout sélectionner", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        mainMenu.addItem(editItem)

        NSApp.mainMenu = mainMenu
    }
}
