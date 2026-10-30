import SwiftUI

struct DevServersView: View {
    @ObservedObject var store: DevServerStore

    var body: some View {
        Group {
            if store.servers.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(store.servers) { server in
                            DevServerRow(server: server, store: store)
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "server.rack")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(.white.opacity(0.35))
            Text(store.hasLoaded ? "Aucun serveur de dev en marche" : "Recherche…")
                .font(.system(size: 13, weight: .semibold))
            Text("Lance par exemple « npm run dev » dans l'onglet Terminal : il apparaîtra ici avec son port.")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.04)))
    }
}

private struct DevServerRow: View {
    let server: DevServer
    @ObservedObject var store: DevServerStore
    @State private var confirmingStop = false
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Color.green)
                .frame(width: 8, height: 8)
                .shadow(color: .green.opacity(0.7), radius: 4)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(server.project)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(server.kind)
                        .font(.system(size: 10.5, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(.white.opacity(0.1)))
                        .foregroundStyle(.white.opacity(0.75))
                }
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                ForEach(server.ports.prefix(3), id: \.self) { port in
                    Button { store.open(server, port: port) } label: {
                        Text(":\(String(port))")
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(.white.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .help("Ouvrir http://localhost:\(String(port))")
                }
            }

            Button {
                if confirmingStop {
                    store.stop(server)
                } else {
                    confirmingStop = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { confirmingStop = false }
                }
            } label: {
                Group {
                    if confirmingStop {
                        Text("Arrêter ?").font(.system(size: 11, weight: .semibold))
                    } else {
                        Image(systemName: "stop.fill").font(.system(size: 10, weight: .bold))
                    }
                }
                .foregroundStyle(confirmingStop ? .white : .white.opacity(0.6))
                .frame(minWidth: 26, minHeight: 24)
                .padding(.horizontal, confirmingStop ? 8 : 0)
                .background(Capsule().fill(confirmingStop ? Color.red.opacity(0.85) : .white.opacity(0.08)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Arrêter le serveur (comme un Ctrl+C)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(isHovered ? 0.1 : 0.06)))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { store.open(server) }
        .animation(.easeOut(duration: 0.15), value: confirmingStop)
    }

    private var subtitle: String {
        var parts: [String] = []
        if let started = server.startedAt {
            parts.append("depuis \(Format.duration(seconds: Date().timeIntervalSince(started)))")
        }
        parts.append("PID \(server.pid)")
        if let directory = server.shortDirectory { parts.append(directory) }
        return parts.joined(separator: " · ")
    }
}
