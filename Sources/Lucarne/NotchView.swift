import SwiftUI

/// Forme de l'encoche : petites « oreilles » concaves en haut, coins arrondis en bas.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.minX + topRadius, y: rect.minY + topRadius),
                          control: CGPoint(x: rect.minX + topRadius, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + topRadius, y: rect.maxY - bottomRadius))
        path.addQuadCurve(to: CGPoint(x: rect.minX + topRadius + bottomRadius, y: rect.maxY),
                          control: CGPoint(x: rect.minX + topRadius, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - topRadius - bottomRadius, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - topRadius, y: rect.maxY - bottomRadius),
                          control: CGPoint(x: rect.maxX - topRadius, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - topRadius, y: rect.minY + topRadius))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                          control: CGPoint(x: rect.maxX - topRadius, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

struct NotchRootView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var usage: UsageStore
    let servers: DevServerStore
    let loginItem: LoginItem
    let chat: ClaudeChat
    let terminal: TerminalSession
    let onQuit: () -> Void
    let onClaudeLogin: () -> Void

    /// L'indicateur Claude reste affiché en permanence quand l'encoche est fermée.
    private var showsSideIndicators: Bool {
        !model.isExpanded
    }

    private var topRadius: CGFloat { model.isExpanded ? 14 : 6 }
    private var bottomRadius: CGFloat { model.isExpanded ? 26 : 12 }

    private var shapeSize: CGSize {
        if model.isExpanded { return model.expandedSize }
        let sides = showsSideIndicators ? 2 * model.sideWidth : 0
        return CGSize(width: model.notchSize.width + sides + 2 * topRadius, height: model.notchSize.height)
    }

    var body: some View {
        if model.placement == .menuBar {
            menuBarPanel
        } else {
            notchPanel
        }
    }

    /// Barre des menus : un panneau arrondi classique, qui apparaît sous l'icône.
    private var menuBarPanel: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.black)
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.white.opacity(0.1)))
                .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
            if model.isExpanded {
                ExpandedView(model: model, usage: usage, servers: servers, loginItem: loginItem, chat: chat,
                             terminal: terminal, onQuit: onQuit, onClaudeLogin: onClaudeLogin)
                    .padding(.horizontal, 6)
                    .padding(.top, 4)
            }
        }
        .frame(width: model.expandedSize.width, height: model.expandedSize.height)
        .opacity(model.isExpanded ? 1 : 0)
        .scaleEffect(model.isExpanded ? 1 : 0.97, anchor: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: model.isExpanded)
        .preferredColorScheme(.dark)
    }

    private var notchPanel: some View {
        ZStack(alignment: .top) {
            NotchShape(topRadius: topRadius, bottomRadius: bottomRadius)
                .fill(Color.black)
                .shadow(color: .black.opacity(model.isExpanded ? 0.45 : 0), radius: 18, y: 8)

            if model.isExpanded {
                ExpandedView(model: model, usage: usage, servers: servers, loginItem: loginItem, chat: chat,
                             terminal: terminal, onQuit: onQuit, onClaudeLogin: onClaudeLogin)
                    .padding(.horizontal, topRadius)
                    .transition(.opacity.animation(.easeOut(duration: 0.18).delay(0.08)))
            } else if showsSideIndicators {
                CollapsedIndicators(model: model, usage: usage)
                    .padding(.horizontal, topRadius)
                    .transition(.opacity)
            }
        }
        .frame(width: shapeSize.width, height: shapeSize.height)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.36, dampingFraction: 0.82), value: model.isExpanded)
        .animation(.spring(response: 0.36, dampingFraction: 0.82), value: showsSideIndicators)
        .preferredColorScheme(.dark)
    }
}

/// Encoche fermée : le pourcentage de la fenêtre Claude Code, à droite. Grisé à 0 %
/// quand aucune fenêtre n'est en cours (elle démarrera au prochain message).
private struct CollapsedIndicators: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var usage: UsageStore

    private var isActive: Bool { usage.claude.activeBlock != nil }

    private var label: String {
        guard usage.hasLoaded else { return "–" }
        return "\(Int(((usage.claude.blockPercent ?? 0) * 100).rounded())) %"
    }

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: "sparkle")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isActive ? Color.claude : .white.opacity(0.35))
                .frame(width: model.sideWidth)
            Spacer(minLength: model.notchSize.width)
            Text(label)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(isActive ? 0.9 : 0.4))
                .frame(width: model.sideWidth)
        }
        .animation(.easeOut(duration: 0.3), value: isActive)
        .frame(height: model.notchSize.height)
    }
}

private struct ExpandedView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var usage: UsageStore
    @ObservedObject var servers: DevServerStore
    @ObservedObject var loginItem: LoginItem
    let chat: ClaudeChat
    let terminal: TerminalSession
    let onQuit: () -> Void
    let onClaudeLogin: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                TabButton(title: "Terminal", symbol: "terminal", isSelected: model.tab == .terminal) {
                    model.tab = .terminal
                }
                TabButton(title: "Serveurs", symbol: "server.rack", isSelected: model.tab == .servers,
                          badge: servers.servers.isEmpty ? nil : servers.servers.count) {
                    model.tab = .servers
                    servers.refresh()
                }
                TabButton(title: "Claude", symbol: "sparkle", isSelected: model.tab == .claude) {
                    model.tab = .claude
                    usage.refresh()
                    usage.requestFreshPercent()
                    chat.refresh()
                }
                Spacer(minLength: model.placement == .notch ? model.notchSize.width + 8 : 12)
                Text("⌃`")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.4))
                    .help("Ctrl + ` ouvre et ferme le terminal")
                Menu {
                    Picker("Afficher Lucarne", selection: $model.placementSetting) {
                        Text("Automatiquement (encoche si l'écran en a une)").tag(NotchModel.PlacementSetting.automatic)
                        Text("Dans l'encoche").tag(NotchModel.PlacementSetting.notch)
                        Text("Dans la barre des menus").tag(NotchModel.PlacementSetting.menuBar)
                    }
                    Toggle("Ouvrir au démarrage du Mac", isOn: Binding(
                        get: { loginItem.isEnabled },
                        set: { loginItem.setEnabled($0) }
                    ))
                    if loginItem.needsApproval {
                        Button("Autoriser dans Réglages Système…") { loginItem.openSystemSettings() }
                    }
                    Divider()
                    Button("Quitter Lucarne", action: onQuit)
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(width: 24, height: 22)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Réglages de Lucarne")
            }
            .padding(.horizontal, 14)
            .frame(height: model.placement == .notch ? max(model.notchSize.height, 30) : 34)

            Group {
                switch model.tab {
                case .terminal:
                    TerminalContainer(session: terminal)
                case .servers:
                    DevServersView(store: servers)
                case .claude:
                    AIUsageView(usage: usage, chat: chat, onLogin: onClaudeLogin)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct TabButton: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    var badge: Int? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                if let badge {
                    Text("\(badge)")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.green))
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .foregroundStyle(.white.opacity(isSelected ? 1 : 0.55))
            .background(Capsule().fill(.white.opacity(isSelected ? 0.14 : 0)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

extension Color {
    static let claude = Color(red: 0.85, green: 0.47, blue: 0.34)
}
