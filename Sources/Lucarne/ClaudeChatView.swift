import SwiftUI

struct ClaudeChatView: View {
    @ObservedObject var chat: ClaudeChat
    let onLogin: () -> Void
    @State private var draft = ""

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 12)
                .frame(height: 36)
            Rectangle().fill(.white.opacity(0.08)).frame(height: 1)

            switch chat.availability {
            case .checking:
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .notInstalled:
                Notice(symbol: "exclamationmark.triangle", title: "Claude Code n'est pas installé",
                       text: "Le chat passe par Claude Code, avec ton abonnement Claude.") {
                    Button("Installer Claude Code") {
                        if let url = URL(string: "https://claude.com/claude-code") { NSWorkspace.shared.open(url) }
                    }
                    Button("Vérifier à nouveau") { chat.refresh() }
                }
            case .notLoggedIn:
                Notice(symbol: "person.crop.circle.badge.exclamationmark", title: "Connecte Claude Code une fois",
                       text: "Le chat utilise ton abonnement Claude. Clique sur « Se connecter », puis valide dans ton navigateur.") {
                    Button("Se connecter", action: onLogin)
                        .buttonStyle(.borderedProminent)
                        .tint(Color.claude)
                    Button("C'est fait") { chat.refresh() }
                }
            case .ready:
                conversation
                inputBar
                    .padding(10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.06)))
    }

    // MARK: En-tête : discussion vierge ou projet

    private var header: some View {
        HStack(spacing: 8) {
            Menu {
                Button { chat.start(.blank) } label: { Label("Discussion vierge", systemImage: "bubble.left") }
                if !chat.projects.isEmpty {
                    Divider()
                    Section("Dans un projet") {
                        ForEach(chat.projects) { project in
                            Menu(project.name) {
                                Button("Nouvelle discussion") { chat.start(.project(project)) }
                                if !project.sessions.isEmpty {
                                    Section("Reprendre une discussion") {
                                        ForEach(project.sessions) { session in
                                            Button(session.title) { chat.start(.resume(project, session)) }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: contextSymbol)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.claude)
                    Text(contextTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .foregroundStyle(.white)
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.visible)
            .fixedSize(horizontal: false, vertical: true)
            .help("Choisir une discussion vierge ou un projet")

            Spacer(minLength: 4)

            Button { chat.start(chat.context) } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 24, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Recommencer la discussion")
            .disabled(chat.messages.isEmpty && !chat.isRunning)
        }
    }

    private var contextTitle: String {
        switch chat.context {
        case .blank: return "Discussion vierge"
        case .project(let project): return project.name
        case .resume(let project, let session): return "\(project.name) · \(session.title)"
        }
    }

    private var contextSymbol: String {
        switch chat.context {
        case .blank: return "bubble.left.fill"
        case .project: return "folder.fill"
        case .resume: return "arrow.uturn.forward"
        }
    }

    // MARK: Messages

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if chat.messages.isEmpty {
                        emptyState
                    }
                    ForEach(chat.messages) { message in
                        MessageRow(message: message)
                    }
                    if chat.isRunning, chat.messages.last?.role != .assistant {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text("Claude réfléchit…")
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                    }
                    Color.clear.frame(height: 1).id("bas")
                }
                .padding(12)
            }
            .scrollIndicators(.never)
            .onChange(of: chat.messages) {
                proxy.scrollTo("bas", anchor: .bottom)
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(emptyTitle)
                .font(.system(size: 13, weight: .semibold))
            Text(emptyText)
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }

    private var emptyTitle: String {
        switch chat.context {
        case .blank: return "Pose une question rapide à Claude"
        case .project(let project): return "Discussion dans « \(project.name) »"
        case .resume(_, let session): return "Reprise de « \(session.title) »"
        }
    }

    private var emptyText: String {
        switch chat.context {
        case .blank:
            return "Pour qu'il puisse lire ton code, choisis un projet dans le menu en haut."
        case .project:
            return "Claude peut lire les fichiers du projet pour te répondre, sans rien modifier."
        case .resume:
            return "Claude se souvient de la discussion. Tu continues dans une copie : l'originale n'est pas modifiée."
        }
    }

    // MARK: Saisie

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(placeholder, text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .lineLimit(1...4)
                // Entrée envoie, ⌥ Entrée (ou ⇧ Entrée) passe à la ligne.
                .onKeyPress(keys: [.return], phases: .down) { press in
                    if press.modifiers.contains(.option) || press.modifiers.contains(.shift) { return .ignored }
                    send()
                    return .handled
                }
                .onSubmit(send)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.08)))

            if chat.isRunning {
                Button { chat.stop() } label: {
                    Image(systemName: "stop.circle.fill").font(.system(size: 22))
                        .foregroundStyle(.white.opacity(0.8))
                }
                .buttonStyle(.plain)
                .help("Arrêter la réponse")
            } else {
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 22))
                        .foregroundStyle(draft.trimmingCharacters(in: .whitespaces).isEmpty ? .white.opacity(0.25) : Color.claude)
                }
                .buttonStyle(.plain)
                .help("Envoyer (Entrée) · ⌥ Entrée pour aller à la ligne")
            }
        }
    }

    private var placeholder: String {
        chat.context.project.map { "Demande à Claude, sur \($0.name)…" } ?? "Demande à Claude…"
    }

    private func send() {
        let text = draft
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !chat.isRunning else { return }
        draft = ""
        chat.send(text)
    }
}

// MARK: - Éléments

private struct Notice<Actions: View>: View {
    let symbol: String
    let title: String
    let text: String
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(.white.opacity(0.4))
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 330)
            HStack(spacing: 8) { actions }
                .controlSize(.regular)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(16)
    }
}

private struct MessageRow: View {
    let message: ChatMessage

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 40)
                Text(message.text)
                    .font(.system(size: 12))
                    .textSelection(.enabled)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.13)))
            }
        case .assistant:
            MarkdownText(text: message.text)
        case .activity:
            Label(message.text, systemImage: "doc.text.magnifyingglass")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
        case .error:
            Label(message.text, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
                .textSelection(.enabled)
        }
    }
}

/// Markdown simple : gras, italique, `code` en ligne, titres, et blocs de code ```.
private struct MarkdownText: View {
    let text: String

    private struct Segment {
        let text: String
        let isCode: Bool
    }

    private var segments: [Segment] {
        text.components(separatedBy: "```").enumerated().compactMap { index, part in
            if index % 2 == 1 {
                var lines = part.components(separatedBy: "\n")
                // Première ligne d'un bloc : le langage (« swift », « bash »…).
                if let first = lines.first, !first.contains(" "), first.count < 20 { lines.removeFirst() }
                let code = lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
                return code.isEmpty ? nil : Segment(text: code, isCode: true)
            }
            let prose = part.trimmingCharacters(in: .newlines)
            return prose.isEmpty ? nil : Segment(text: prose, isCode: false)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                if segment.isCode {
                    Text(segment.text)
                        .font(.system(size: 11, design: .monospaced))
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.black.opacity(0.4)))
                } else {
                    Text(Self.attributed(segment.text))
                        .font(.system(size: 12))
                }
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func attributed(_ prose: String) -> AttributedString {
        // Les titres « ## … » deviennent du gras.
        let lines = prose.components(separatedBy: "\n").map { line -> String in
            guard let range = line.range(of: "^#{1,6} +", options: .regularExpression) else { return line }
            return "**\(line[range.upperBound...])**"
        }
        let source = lines.joined(separator: "\n")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: source, options: options)) ?? AttributedString(source)
    }
}
