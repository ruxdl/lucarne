import AppKit
import Combine
import SwiftUI

/// Panneau sans bordure posé sur l'encoche, au-dessus de la barre des menus.
/// « Non activant » : il peut recevoir le clavier (pour le terminal) sans
/// faire passer l'app au premier plan ni voler la barre des menus.
final class NotchPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class NotchModel: ObservableObject {
    enum Tab: String, CaseIterable {
        case terminal, servers, claude
    }

    /// Où vit Lucarne : dans l'encoche, ou dans la barre des menus (écran sans encoche).
    enum Placement { case notch, menuBar }

    enum PlacementSetting: String, CaseIterable {
        /// Encoche si l'écran principal en a une, barre des menus sinon (écran externe).
        case automatic, notch, menuBar
    }

    @Published var placement: Placement = .notch
    @Published var placementSetting = PlacementSetting(rawValue: UserDefaults.standard.string(forKey: "placement") ?? "") ?? .automatic {
        didSet {
            UserDefaults.standard.set(placementSetting.rawValue, forKey: "placement")
            onPlacementChange?()
        }
    }
    var onPlacementChange: (() -> Void)?

    @Published var isExpanded = false
    @Published var tab: Tab = .terminal
    @Published var notchSize = CGSize(width: 200, height: 32)
    @Published var hasNotch = true

    let expandedSize = CGSize(width: 780, height: 400)
    /// Largeur des indicateurs affichés de part et d'autre de l'encoche fermée.
    let sideWidth: CGFloat = 46
    /// Marge autour du panneau ouvert, pour que l'ombre ne soit pas coupée.
    let shadowMargin: CGFloat = 30
}

@MainActor
final class NotchController: NSObject, NSWindowDelegate {
    let model = NotchModel()
    let usage = UsageStore()
    let servers = DevServerStore()
    let loginItem = LoginItem()
    let chat = ClaudeChat()
    let terminal = TerminalSession()

    private let panel = NotchPanel()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var cancellables: Set<AnyCancellable> = []
    private var notchRect: CGRect = .zero
    /// Le panneau ouvert, en coordonnées écran.
    private var expandedRect: CGRect = .zero
    private var trackingTimer: Timer?
    private var usageTimer: Timer?
    private var liveTimer: Timer?
    private var liveTicks = 0
    private var hoverSince: Date?
    private var leaveSince: Date?
    private var openedByHotKey = false
    /// Vrai quand on tape dans le terminal (clic dedans ou Ctrl+`). On ne se fie pas
    /// à `isKeyWindow` : le panneau peut rester « clé » pour l'app sans recevoir le clavier.
    private var hasKeyboardFocus = false
    private var eventMonitors: [Any] = []

    func start() {
        let root = NotchRootView(model: model, usage: usage, servers: servers, loginItem: loginItem, chat: chat,
                                 terminal: terminal, onQuit: { NSApp.terminate(nil) },
                                 onClaudeLogin: { [weak self] in self?.startClaudeLogin() })
        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = []
        panel.contentView = hosting
        panel.delegate = self

        setUpStatusItem()
        model.onPlacementChange = { [weak self] in
            self?.collapse()
            self?.layout()
        }
        chat.onRateLimit = { [weak self] limit in self?.usage.record(limit) }

        layout()
        panel.orderFrontRegardless()
        // L'icône de la barre des menus n'est placée qu'après le lancement.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.layout() }

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
        }

        // On suit la souris par sondage léger : pas besoin d'autorisation
        // d'accessibilité, et la fenêtre reste transparente aux clics une fois fermée.
        trackingTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 20.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.trackMouse() }
        }
        // En fond : l'usage Claude toutes les minutes (pour l'indicateur à côté de l'encoche).
        usageTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.usage.refresh() }
        }
        // Encoche ouverte : l'onglet affiché se met à jour en direct.
        liveTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshVisibleTab() }
        }
        usage.refresh()
        servers.refresh()

        // Clic dans le terminal : il prend le clavier et l'encoche reste ouverte.
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handleLocalClick(event) }
            return event
        }) { eventMonitors.append(monitor) }
        // Clic dans une autre app : on rend la main et on referme.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.handleOutsideClick() }
        }) { eventMonitors.append(monitor) }
    }

    // MARK: Barre des menus

    private func setUpStatusItem() {
        guard let button = statusItem.button else { return }
        let image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "Lucarne")
        image?.isTemplate = true
        button.image = image
        button.imagePosition = .imageLeading
        button.target = self
        button.action = #selector(statusItemClicked)
        statusItem.isVisible = false

        // Le % de la fenêtre Claude, à côté de l'icône (grisé hors fenêtre).
        usage.$claude.combineLatest(usage.$hasLoaded)
            .receive(on: RunLoop.main)
            .sink { [weak self] claude, loaded in
                let percent = loaded ? "\(Int(((claude.blockPercent ?? 0) * 100).rounded())) %" : "–"
                let color: NSColor = claude.activeBlock == nil ? .secondaryLabelColor : .labelColor
                self?.statusItem.button?.attributedTitle = NSAttributedString(string: " " + percent, attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: color])
            }
            .store(in: &cancellables)
    }

    @objc private func statusItemClicked() {
        if model.isExpanded {
            collapse()
        } else {
            expand(byHotKey: false)
        }
    }

    private func refreshVisibleTab() {
        guard model.isExpanded else { return }
        liveTicks += 1
        switch model.tab {
        case .servers: servers.refresh()                            // toutes les 2 s
        case .claude where liveTicks % 5 == 0: usage.refresh()      // toutes les 10 s
        default: break
        }
    }

    private func handleLocalClick(_ event: NSEvent) {
        guard event.window === panel, model.isExpanded else { return }
        switch model.tab {
        case .terminal:
            guard terminal.view.window != nil else { return }
            let point = terminal.view.convert(event.locationInWindow, from: nil)
            guard terminal.view.bounds.contains(point) else { return }
        case .claude:
            // Clic sous la barre d'onglets (dans le chat) : on va sûrement taper.
            let tabBarBottom = panel.frame.height - max(model.notchSize.height, 30)
            guard event.locationInWindow.y < tabBarBottom else { return }
        case .servers:
            return
        }
        hasKeyboardFocus = true
        panel.makeKey()
    }

    /// « Se connecter » dans le chat : lance `claude auth login` dans l'onglet Terminal.
    private func startClaudeLogin() {
        model.tab = .terminal
        hasKeyboardFocus = true
        panel.makeKey()
        terminal.run("claude auth login")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self else { return }
            self.panel.makeFirstResponder(self.terminal.view)
        }
    }

    private func handleOutsideClick() {
        guard model.isExpanded else { return }
        if model.placement == .menuBar || hasKeyboardFocus || openedByHotKey || !expandedRect.contains(NSEvent.mouseLocation) {
            collapse()
        }
    }

    // MARK: Géométrie

    private func targetScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func layout() {
        let primaryHasNotch = (NSScreen.screens.first?.safeAreaInsets.top ?? 0) > 0
        switch model.placementSetting {
        case .notch: model.placement = .notch
        case .menuBar: model.placement = .menuBar
        case .automatic: model.placement = primaryHasNotch ? .notch : .menuBar
        }
        statusItem.isVisible = model.placement == .menuBar
        if model.placement == .menuBar {
            layoutUnderStatusItem()
            return
        }

        guard let screen = targetScreen() else { return }

        let notchHeight = screen.safeAreaInsets.top
        if notchHeight > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            let width = screen.frame.width - left.width - right.width
            model.notchSize = CGSize(width: width, height: notchHeight)
            model.hasNotch = true
        } else {
            // Écran sans encoche : une petite pilule noire en haut au centre.
            let menuBarHeight = max(screen.frame.maxY - screen.visibleFrame.maxY, 24)
            model.notchSize = CGSize(width: 180, height: menuBarHeight)
            model.hasNotch = false
        }
        notchRect = CGRect(x: screen.frame.midX - model.notchSize.width / 2,
                           y: screen.frame.maxY - model.notchSize.height,
                           width: model.notchSize.width, height: model.notchSize.height)

        let size = CGSize(width: model.expandedSize.width + 2 * model.shadowMargin,
                          height: model.expandedSize.height + model.shadowMargin)
        panel.setFrame(CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                              width: size.width, height: size.height), display: true)
        expandedRect = CGRect(x: screen.frame.midX - model.expandedSize.width / 2, y: screen.frame.maxY - model.expandedSize.height,
                              width: model.expandedSize.width, height: model.expandedSize.height)
    }

    /// Barre des menus : le panneau s'ouvre juste sous l'icône, sans dépasser de l'écran.
    private func layoutUnderStatusItem() {
        // Position de l'icône en coordonnées écran (inconnue tant que la barre ne l'a pas placée).
        let buttonFrame = (statusItem.button?.window?.frame).flatMap { $0.width > 0 && $0.height > 0 ? $0 : nil }
        guard let screen = statusItem.button?.window?.screen ?? NSScreen.screens.first else { return }
        let width = model.expandedSize.width, height = model.expandedSize.height, margin = model.shadowMargin
        let visible = screen.visibleFrame
        let anchor = buttonFrame?.midX ?? (visible.maxX - width / 2)
        let left = min(max(anchor - width / 2, visible.minX + 8), visible.maxX - 8 - width)
        let top = visible.maxY - 6
        expandedRect = CGRect(x: left, y: top - height, width: width, height: height)
        panel.setFrame(CGRect(x: left - margin, y: top - height - margin, width: width + 2 * margin, height: height + margin),
                       display: true)
    }

    /// Zone qui ouvre l'encoche au survol (encoche + indicateurs latéraux).
    private var collapsedHoverRect: CGRect {
        let extra = model.sideWidth
        return CGRect(x: notchRect.minX - extra, y: notchRect.minY,
                      width: notchRect.width + 2 * extra, height: notchRect.height + 2)
    }

    // MARK: Ouverture / fermeture

    private func trackMouse() {
        // Barre des menus : on ouvre et ferme au clic, pas au survol.
        guard model.placement == .notch else { return }
        let mouse = NSEvent.mouseLocation

        if !model.isExpanded {
            guard collapsedHoverRect.contains(mouse) else { hoverSince = nil; return }
            if let since = hoverSince {
                if Date().timeIntervalSince(since) > 0.12 { expand(byHotKey: false) }
            } else {
                hoverSince = Date()
            }
            return
        }

        // Tant qu'on tape dans le terminal (ou qu'on l'a ouvert au clavier),
        // l'encoche reste ouverte même si la souris s'en va.
        if hasKeyboardFocus || openedByHotKey { leaveSince = nil; return }

        if expandedRect.insetBy(dx: -16, dy: -16).contains(mouse) {
            leaveSince = nil
        } else if let since = leaveSince {
            if Date().timeIntervalSince(since) > 0.35 { collapse() }
        } else {
            leaveSince = Date()
        }
    }

    private func expand(byHotKey: Bool) {
        openedByHotKey = byHotKey
        hoverSince = nil
        leaveSince = nil
        if model.placement == .menuBar { layoutUnderStatusItem() }
        panel.ignoresMouseEvents = false
        model.isExpanded = true
        usage.refresh()
        servers.refresh()
        loginItem.refresh() // l'utilisateur a pu le changer dans Réglages Système
        if model.tab == .claude {
            chat.refresh()
            usage.requestFreshPercent()
        }
    }


    private func collapse() {
        guard model.isExpanded else { return }
        model.isExpanded = false
        openedByHotKey = false
        leaveSince = nil
        panel.ignoresMouseEvents = true
        if hasKeyboardFocus || panel.isKeyWindow {
            // Rend le clavier à l'app qui était au premier plan.
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        hasKeyboardFocus = false
    }

    /// Ctrl + ` : ouvre l'encoche sur le terminal, prêt à taper, ou la referme.
    func toggleTerminal() {
        if model.isExpanded, model.tab == .terminal, hasKeyboardFocus {
            collapse()
            return
        }
        model.tab = .terminal
        expand(byHotKey: true)
        hasKeyboardFocus = true
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self else { return }
            self.panel.makeFirstResponder(self.terminal.view)
        }
    }

    // MARK: NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        if hasKeyboardFocus || openedByHotKey { collapse() }
    }
}
