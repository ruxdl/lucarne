import Foundation

/// Un dossier où tu as déjà utilisé Claude Code, avec ses discussions récentes.
struct ClaudeProject: Identifiable, Equatable {
    let path: String
    let sessions: [ClaudeSession]
    let lastActivity: Date

    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
}

struct ClaudeSession: Identifiable, Equatable {
    let id: String
    let title: String
    let date: Date
}

struct ChatMessage: Identifiable, Equatable {
    enum Role { case user, assistant, activity, error }

    let id = UUID()
    let role: Role
    var text: String
}

/// Chat rapide avec Claude, via le CLI `claude -p` de Claude Code (ton abonnement Claude).
@MainActor
final class ClaudeChat: ObservableObject {
    enum Availability: Equatable { case checking, notInstalled, notLoggedIn, ready }

    enum Context: Equatable {
        case blank
        case project(ClaudeProject)
        /// Reprend une discussion existante… dans une copie, pour ne pas toucher à l'originale.
        case resume(ClaudeProject, ClaudeSession)

        var project: ClaudeProject? {
            switch self {
            case .blank: return nil
            case .project(let project), .resume(let project, _): return project
            }
        }
    }

    @Published private(set) var availability: Availability = .checking
    @Published private(set) var context: Context = .blank
    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var isRunning = false
    @Published private(set) var projects: [ClaudeProject] = []
    /// Appelé quand une réponse renvoie l'heure officielle de réinitialisation.
    var onRateLimit: ((ClaudeOfficialLimit) -> Void)?

    private var executable: String?
    private var sessionID: String?
    private var process: Process?
    private var buffer = Data()
    private var errorOutput = Data()
    /// Index de la bulle de Claude en cours d'écriture (remis à zéro à chaque nouveau message).
    private var currentAssistantIndex: Int?
    private var sawTextDelta = false
    private var turnHasAnswer = false

    /// Dossier vide où tournent les discussions vierges (aucun projet ouvert).
    nonisolated static let blankDirectory: URL = {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Lucarne/Chat", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    // MARK: Disponibilité et projets

    func refresh() {
        DispatchQueue.global(qos: .userInitiated).async {
            let executable = ClaudeCLI.locate()
            let loggedIn = executable.map(ClaudeCLI.isLoggedIn) ?? false
            let projects = ClaudeProjectScanner.scan(excluding: Self.blankDirectory.path)
            DispatchQueue.main.async {
                self.executable = executable
                self.projects = projects
                self.availability = executable == nil ? .notInstalled : (loggedIn ? .ready : .notLoggedIn)
            }
        }
    }

    func start(_ context: Context) {
        stop()
        self.context = context
        messages = []
        sessionID = nil
    }

    // MARK: Envoi

    func send(_ rawText: String) {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isRunning, let executable else { return }

        messages.append(ChatMessage(role: .user, text: text))
        isRunning = true
        turnHasAnswer = false
        currentAssistantIndex = nil
        buffer = Data()
        errorOutput = Data()

        var arguments = ["-p", text, "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                         "--append-system-prompt", systemPrompt]
        if context.project == nil {
            arguments += ["--tools", ""]
        } else {
            // Lecture seule : Claude peut lire le projet pour répondre, jamais le modifier.
            arguments += ["--tools", "Read,Glob,Grep"]
        }
        if let sessionID {
            arguments += ["--resume", sessionID]
        } else if case .resume(_, let session) = context {
            arguments += ["--resume", session.id, "--fork-session"]
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = context.project.map { URL(fileURLWithPath: $0.path) } ?? Self.blankDirectory
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        process.standardInput = FileHandle.nullDevice

        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            DispatchQueue.main.async { self?.receive(data) }
        }
        errors.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            DispatchQueue.main.async { self?.errorOutput.append(data) }
        }
        process.terminationHandler = { [weak self] finished in
            output.fileHandleForReading.readabilityHandler = nil
            errors.fileHandleForReading.readabilityHandler = nil
            let rest = output.fileHandleForReading.readDataToEndOfFile()
            let status = finished.terminationStatus
            DispatchQueue.main.async {
                guard let self, self.process === finished else { return }
                if !rest.isEmpty { self.receive(rest) }
                self.finish(status: status)
            }
        }

        do {
            try process.run()
            self.process = process
        } catch {
            isRunning = false
            messages.append(ChatMessage(role: .error, text: "Impossible de lancer Claude Code : \(error.localizedDescription)"))
        }
    }

    func stop() {
        guard let process else { return }
        self.process = nil
        process.terminate()
        isRunning = false
    }

    private var systemPrompt: String {
        var prompt = """
        Tu réponds dans Lucarne, un petit chat ouvert depuis l'encoche du Mac. \
        Réponds en français, de façon courte et directe, en Markdown simple.
        """
        if let project = context.project {
            prompt += " Le projet ouvert est « \(project.name) ». Tu peux lire ses fichiers (Read, Glob, Grep) mais rien modifier ni exécuter : si on te demande un changement, montre le code à modifier."
        } else {
            prompt += " Aucun projet n'est ouvert : c'est une discussion libre."
        }
        return prompt
    }

    // MARK: Flux JSON de `claude -p --output-format stream-json`

    private func receive(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            if let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] {
                handle(object)
            }
        }
    }

    private func handle(_ event: [String: Any]) {
        switch event["type"] as? String {
        case "system":
            if let id = event["session_id"] as? String { sessionID = id }

        case "stream_event":
            guard let inner = event["event"] as? [String: Any] else { return }
            switch inner["type"] as? String {
            case "message_start":
                currentAssistantIndex = nil
                sawTextDelta = false
            case "content_block_delta":
                if let delta = inner["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
                   let text = delta["text"] as? String {
                    sawTextDelta = true
                    appendAssistant(text)
                }
            default: break
            }

        case "assistant":
            guard let message = event["message"] as? [String: Any],
                  let content = message["content"] as? [[String: Any]] else { return }
            for block in content {
                switch block["type"] as? String {
                case "text" where !sawTextDelta:
                    appendAssistant(block["text"] as? String ?? "")
                case "tool_use":
                    messages.append(ChatMessage(role: .activity, text: Self.describeTool(block)))
                    currentAssistantIndex = nil
                default: break
                }
            }

        case "rate_limit_event":
            if let limit = ClaudeLimitProbe.parse(event) { onRateLimit?(limit) }

        case "result":
            if let id = event["session_id"] as? String { sessionID = id }
            if event["is_error"] as? Bool == true {
                let text = event["result"] as? String ?? "Erreur inconnue"
                if text.localizedCaseInsensitiveContains("not logged in") || text.contains("/login") {
                    availability = .notLoggedIn
                }
                // Le message d'erreur a pu arriver comme une réponse de Claude : on le remplace.
                if let index = currentAssistantIndex, messages[index].text == text {
                    messages.remove(at: index)
                    currentAssistantIndex = nil
                }
                messages.append(ChatMessage(role: .error, text: text))
            }

        default: break
        }
    }

    private func appendAssistant(_ text: String) {
        guard !text.isEmpty else { return }
        turnHasAnswer = true
        if let index = currentAssistantIndex, messages.indices.contains(index) {
            messages[index].text += text
        } else {
            messages.append(ChatMessage(role: .assistant, text: text))
            currentAssistantIndex = messages.count - 1
        }
    }

    private func finish(status: Int32) {
        process = nil
        isRunning = false
        if status != 0, !turnHasAnswer, messages.last?.role != .error {
            let details = String(decoding: errorOutput, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            messages.append(ChatMessage(role: .error, text: details.isEmpty ? "Claude Code s'est arrêté (code \(status))." : details))
        }
    }

    private static func describeTool(_ block: [String: Any]) -> String {
        let input = block["input"] as? [String: Any] ?? [:]
        switch block["name"] as? String {
        case "Read":
            let file = (input["file_path"] as? String).map { ($0 as NSString).lastPathComponent } ?? "un fichier"
            return "Lit \(file)"
        case "Glob":
            return "Cherche les fichiers \(input["pattern"] as? String ?? "")"
        case "Grep":
            return "Cherche « \(input["pattern"] as? String ?? "") »"
        case let name?:
            return "Utilise \(name)"
        default:
            return "Travaille…"
        }
    }
}

// MARK: - CLI

enum ClaudeCLI {
    /// Emplacements habituels de `claude`, puis le PATH de ton shell (l'app lancée au
    /// démarrage n'hérite pas du PATH du terminal).
    static func locate() -> String? {
        let home = NSHomeDirectory()
        let candidates = ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude",
                          "\(home)/.claude/local/claude"]
        if let found = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return found
        }
        let path = Shell.run(Shell.loginShell, ["-lc", "command -v claude"]).trimmingCharacters(in: .whitespacesAndNewlines)
        return FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }

    static func isLoggedIn(_ executable: String) -> Bool {
        let output = Shell.run(executable, ["auth", "status", "--json"])
        guard let data = output.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return object["loggedIn"] as? Bool ?? false
    }
}

// MARK: - Projets Claude Code

/// Lit `~/.claude/projects` : un dossier par projet, un fichier `.jsonl` par discussion.
enum ClaudeProjectScanner {
    static func scan(excluding excludedPath: String) -> [ClaudeProject] {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let folders = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return [] }

        var projects: [ClaudeProject] = []
        for folder in folders {
            guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { continue }
            let sessions = files
                .filter { $0.pathExtension == "jsonl" }
                .map { ($0, (try? $0.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast) }
                .sorted { $0.1 > $1.1 }
                .prefix(8)

            var path: String?
            var summaries: [ClaudeSession] = []
            for (file, date) in sessions {
                let head = readHead(of: file)
                path = path ?? head.cwd
                summaries.append(ClaudeSession(id: file.deletingPathExtension().lastPathComponent,
                                               title: head.title ?? "Discussion du \(date.formatted(date: .abbreviated, time: .shortened))",
                                               date: date))
            }
            // Pas les dossiers internes (~/Library : app Claude, chat vierge de Lucarne) ni temporaires.
            guard let path, path != excludedPath, !path.hasPrefix(NSHomeDirectory() + "/Library/"),
                  !path.hasPrefix("/private/var/folders/"),
                  FileManager.default.fileExists(atPath: path), let last = summaries.first?.date else { continue }
            projects.append(ClaudeProject(path: path, sessions: summaries, lastActivity: last))
        }
        return Array(projects.sorted { $0.lastActivity > $1.lastActivity }.prefix(12))
    }

    /// Dossier du projet et titre de la discussion (son résumé, sinon ta première demande).
    private static func readHead(of file: URL) -> (cwd: String?, title: String?) {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return (nil, nil) }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: 512 * 1024)) ?? Data()

        var cwd: String?
        var summary: String?
        var firstPrompt: String?
        for line in data.split(separator: 0x0A) {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else { continue }
            if cwd == nil { cwd = object["cwd"] as? String }
            if summary == nil, object["type"] as? String == "summary" { summary = object["summary"] as? String }
            if firstPrompt == nil, object["type"] as? String == "user", object["isMeta"] as? Bool != true,
               let message = object["message"] as? [String: Any] {
                firstPrompt = promptText(message["content"])
            }
            // Les résumés sont écrits en tête de fichier : arrivé à la première demande, on a tout.
            if cwd != nil, summary != nil || firstPrompt != nil { break }
        }
        let title = (summary ?? firstPrompt).map { String($0.prefix(70)) }
        return (cwd, title)
    }

    private static func promptText(_ content: Any?) -> String? {
        var texts: [String] = []
        if let string = content as? String {
            texts = [string]
        } else if let blocks = content as? [[String: Any]] {
            texts = blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
        }
        for text in texts {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            // Rappels système et commandes internes : ce n'est pas ce que tu as tapé.
            if trimmed.hasPrefix("<system-reminder>") || trimmed.hasPrefix("<command-") || trimmed.hasPrefix("<local-command") { continue }
            let clean = trimmed.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            if !clean.isEmpty { return clean }
        }
        return nil
    }
}
