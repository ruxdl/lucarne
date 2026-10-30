import Foundation
import ServiceManagement

/// Ouverture de Lucarne au démarrage du Mac, via la liste « Ouvrir à l'ouverture de
/// session » de macOS (Réglages Système › Général › Ouverture).
@MainActor
final class LoginItem: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var needsApproval = false

    private let service = SMAppService.mainApp

    init() {
        refresh()
    }

    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            NSLog("Lucarne : ouverture au démarrage impossible à modifier (\(error.localizedDescription))")
        }
        refresh()
    }

    func refresh() {
        isEnabled = service.status == .enabled
        needsApproval = service.status == .requiresApproval
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
