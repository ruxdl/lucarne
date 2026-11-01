import AppKit
import SwiftUI

/// Fenêtre affichée quand on ouvre Lucarne soi-même (depuis Applications, le Finder ou
/// Spotlight) : présentation de l'app et checklist pour l'ouverture au démarrage.
@MainActor
final class WelcomeWindowController {
    private var window: NSWindow?
    private let loginItem: LoginItem
    private let onTry: () -> Void

    init(loginItem: LoginItem, onTry: @escaping () -> Void) {
        self.loginItem = loginItem
        self.onTry = onTry
    }

    /// L'ouverture au démarrage retrouve l'app par son emplacement : il doit être stable.
    static var isInApplications: Bool {
        let path = Bundle.main.bundlePath
        return path.hasPrefix("/Applications/") || path.hasPrefix(NSHomeDirectory() + "/Applications/")
    }

    func show() {
        loginItem.refresh()
        if window == nil {
            let view = WelcomeView(loginItem: loginItem, isInApplications: Self.isInApplications,
                                   onClose: { [weak self] in self?.window?.close() },
                                   onTry: { [weak self] in
                                       self?.window?.close()
                                       self?.onTry()
                                   })
            let hosting = NSHostingView(rootView: view)
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: hosting.fittingSize),
                                  styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            window.title = "Bienvenue dans \(AppInfo.name)"
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            // Toujours sur le Bureau (Space) où l'on se trouve quand on ouvre l'app.
            window.collectionBehavior = [.moveToActiveSpace]
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = NSColor(srgbRed: 0.07, green: 0.075, blue: 0.1, alpha: 1)
            window.contentView = hosting
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        // Au premier plan même si macOS n'a pas encore donné la main à l'app.
        window?.orderFrontRegardless()
    }
}

enum AppInfo {
    static var name: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Lucarne"
    }
}

struct WelcomeView: View {
    @ObservedObject var loginItem: LoginItem
    let isInApplications: Bool
    let onClose: () -> Void
    let onTry: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.top, 34)
                .padding(.bottom, 22)

            VStack(alignment: .leading, spacing: 14) {
                FeatureRow(symbol: "cursorarrow.motionlines", title: "Survole l'encoche",
                           text: "Elle s'ouvre toute seule. Sans encoche : clique sur l'icône dans la barre des menus.")
                FeatureRow(symbol: "terminal", title: "Un terminal, partout",
                           text: "Ctrl + ` l'ouvre ou le ferme, depuis n'importe quelle app.")
                FeatureRow(symbol: "server.rack", title: "Tes serveurs de dev",
                           text: "Projet, port, et un bouton pour les arrêter.")
                FeatureRow(symbol: "sparkle", title: "Claude, dans l'encoche",
                           text: "Tes limites, et un chat rapide : vierge ou dans un projet.")
            }
            .padding(.horizontal, 32)

            startupChecklist
                .padding(.horizontal, 24)
                .padding(.top, 24)

            footer
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
        }
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            LinearGradient(colors: [Color(red: 0.13, green: 0.14, blue: 0.19), Color(red: 0.05, green: 0.05, blue: 0.07)],
                           startPoint: .top, endPoint: .bottom)
        )
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text(AppInfo.name)
                .font(.system(size: 28, weight: .bold, design: .rounded))
            Text("Ton encoche devient un poste de contrôle pour coder.")
                .font(.system(size: 13.5))
                .foregroundStyle(.white.opacity(0.65))
        }
    }

    // MARK: Ouverture au démarrage

    private var startupChecklist: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(loginItem.isEnabled ? "Tout est prêt" : "Pense à l'activer au démarrage")
                .font(.system(size: 14, weight: .semibold))
            Text(loginItem.isEnabled
                 ? "\(AppInfo.name) s'ouvrira toute seule à chaque démarrage du Mac."
                 : "Sinon, il faudra rouvrir \(AppInfo.name) après chaque redémarrage.")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.6))
                .padding(.top, -8)

            ChecklistRow(number: 1, isDone: isInApplications, title: "\(AppInfo.name) est dans le dossier Applications") {
                if !isInApplications {
                    Text("Quitte \(AppInfo.name), glisse-la dans Applications, puis rouvre-la.")
                    Button("Afficher dans le Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    }
                    .buttonStyle(LinkStyle())
                }
            }

            ChecklistRow(number: 2, isDone: loginItem.isEnabled, title: "Ouvrir au démarrage du Mac") {
                if loginItem.needsApproval {
                    Text("Presque : autorise \(AppInfo.name) dans Réglages Système.")
                    Button("Ouvrir Réglages Système") { loginItem.openSystemSettings() }
                        .buttonStyle(LinkStyle())
                }
            } trailing: {
                Toggle("", isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.setEnabled($0) }))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .tint(.green)
                    .disabled(!isInApplications)
            }

            HStack(spacing: 4) {
                Text("À la main : Réglages Système › Général › Ouverture › + › \(AppInfo.name).")
                Button("Ouvrir") { loginItem.openSystemSettings() }
                    .buttonStyle(LinkStyle())
            }
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.45))
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.white.opacity(0.08)))
    }

    private var footer: some View {
        HStack {
            Text("Pour quitter : ⚙︎ dans l'encoche ouverte.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))
            Spacer()
            Button("Fermer", action: onClose)
                .keyboardShortcut(.cancelAction)
                .controlSize(.large)
            Button("Essayer l'encoche", action: onTry)
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .tint(.green)
        }
    }
}

private struct FeatureRow: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.green)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(0.07)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
            }
        }
    }
}

/// Une étape avec une case qui se coche, comme l'icône de l'app.
private struct ChecklistRow<Details: View, Trailing: View>: View {
    let number: Int
    let isDone: Bool
    let title: String
    @ViewBuilder let details: Details
    @ViewBuilder let trailing: Trailing

    init(number: Int, isDone: Bool, title: String,
         @ViewBuilder details: () -> Details, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.number = number
        self.isDone = isDone
        self.title = title
        self.details = details()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isDone ? Color.green : .clear)
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(isDone ? Color.green : .white.opacity(0.35), lineWidth: 1.5)
                if isDone {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(.black)
                } else {
                    Text("\(number)").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.6))
                }
            }
            .frame(width: 20, height: 20)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isDone)

            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13, weight: .medium))
                VStack(alignment: .leading, spacing: 4) { details }
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.6))
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

private struct LinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.green.opacity(configuration.isPressed ? 0.6 : 1))
            .contentShape(Rectangle())
    }
}
