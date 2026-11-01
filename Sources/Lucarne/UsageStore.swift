import Foundation

/// Une fenêtre de 5 h de Claude Code : elle commence à l'heure pile du premier
/// message, et se termine 5 h plus tard (même découpage que l'outil ccusage).
struct ClaudeBlock {
    var start: Date
    var lastActivity: Date
    var tokens: Int
    var messages: Int

    var end: Date { start.addingTimeInterval(ClaudeScanner.blockDuration) }
}

/// Ce que Claude renvoie lui-même : l'heure exacte de réinitialisation de la fenêtre de
/// 5 h et, quand on a pu les relever, les vrais pourcentages de ton abonnement.
struct ClaudeOfficialLimit {
    var resetsAt: Date
    /// « allowed », « allowed_warning » (limite proche) ou « rejected » (limite atteinte).
    var status: String
    /// Vrai % utilisé de la fenêtre de 5 h, et quand il a été relevé.
    var fiveHourPercent: Double?
    var percentMeasuredAt: Date?
    var weekPercent: Double?
    var weekResetsAt: Date?
}

struct ClaudeUsage {
    var activeBlock: ClaudeBlock?
    /// Vrai quand la fenêtre est calée sur l'heure officielle renvoyée par Claude.
    var isOfficialWindow = false
    var limitStatus: String?
    /// Vrai % (dernier relevé, ajusté depuis avec les tokens consommés).
    var officialPercent: Double?
    var percentMeasuredAt: Date?
    var weekPercent: Double?
    /// La plus grosse fenêtre terminée sur les 30 derniers jours : sert de repère pour le %.
    var referenceTokens: Int = 0
    var todayTokens: Int = 0
    var weekTokens: Int = 0
    var lastActivity: Date?

    var blockPercent: Double? {
        guard let block = activeBlock else { return nil }
        if limitStatus == "rejected" { return 1 }
        if let officialPercent { return min(officialPercent / 100, 1) }
        guard referenceTokens > 0 else { return nil }
        return min(Double(block.tokens) / Double(referenceTokens), 1)
    }

    var isNearLimit: Bool { limitStatus == "allowed_warning" || limitStatus == "rejected" }
}

@MainActor
final class UsageStore: ObservableObject {
    @Published private(set) var claude = ClaudeUsage()
    @Published private(set) var hasLoaded = false

    /// Vrai si Claude Code n'a jamais été lancé en mode interactif : pas de % exact possible.
    @Published private(set) var needsClaudeSetup = false

    private let queue = DispatchQueue(label: "lucarne.usage", qos: .utility)
    private let claudeScanner = ClaudeScanner()
    private var isRefreshing = false
    private var official: ClaudeOfficialLimit?
    private var isProbing = false
    private var lastProbeAttempt: Date?
    /// Âge maximal du vrai % en fond (chaque relevé coûte une mini-question à Haiku).
    private let backgroundProbeInterval: TimeInterval = 15 * 60

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        let scanner = claudeScanner
        let official = official
        queue.async {
            let now = Date()
            let claude = scanner.scan(now: now, official: official)
            DispatchQueue.main.async {
                self.claude = claude
                self.hasLoaded = true
                self.isRefreshing = false
                self.probeIfNeeded(maxAge: self.backgroundProbeInterval)
            }
        }
    }

    /// Onglet Claude ouvert : on veut un % frais (relevé de moins de 3 min).
    func requestFreshPercent() {
        probeIfNeeded(maxAge: 3 * 60)
    }

    /// Reçu du chat (heure seulement) ou d'un relevé (heure et pourcentages).
    func record(_ limit: ClaudeOfficialLimit) {
        var merged = limit
        // Le chat ne donne pas de % : on garde le dernier relevé s'il concerne la même fenêtre.
        if merged.fiveHourPercent == nil, let previous = official, previous.resetsAt == merged.resetsAt {
            merged.fiveHourPercent = previous.fiveHourPercent
            merged.percentMeasuredAt = previous.percentMeasuredAt
            merged.weekPercent = previous.weekPercent
            merged.weekResetsAt = previous.weekResetsAt
        }
        official = merged
        refresh()
    }

    /// Relevé seulement si une fenêtre est déjà ouverte d'après les journaux (une
    /// question hors fenêtre en démarrerait une nouvelle) et si le dernier est trop vieux.
    private func probeIfNeeded(maxAge: TimeInterval) {
        guard !isProbing, claude.activeBlock != nil else { return }
        let now = Date()
        if let official, official.resetsAt > now, let measured = official.percentMeasuredAt,
           now.timeIntervalSince(measured) < maxAge { return }
        if let last = lastProbeAttempt, now.timeIntervalSince(last) < min(maxAge, 3 * 60) { return }
        lastProbeAttempt = now
        isProbing = true
        DispatchQueue.global(qos: .utility).async {
            let result = ClaudeLimitProbe.run()
            DispatchQueue.main.async {
                self.isProbing = false
                self.needsClaudeSetup = result.needsSetup
                if let limit = result.limit { self.record(limit) }
            }
        }
    }
}

/// Relève les vrais chiffres de ton abonnement. Claude Code ne les donne qu'à sa barre
/// d'état, en mode interactif, après une première réponse : on le lance donc en coulisse
/// (terminal virtuel), avec une barre d'état qui les écrit dans un fichier, et une question
/// minuscule à Haiku sans aucun outil. Repli : `claude -p`, qui ne donne que l'heure.
enum ClaudeLimitProbe {
    struct Result {
        var limit: ClaudeOfficialLimit?
        var needsSetup = false
    }

    static func run() -> Result {
        guard let executable = ClaudeCLI.locate(), ClaudeCLI.isLoggedIn(executable) else { return Result() }
        let statusFile = FileManager.default.temporaryDirectory.appendingPathComponent("lucarne-statusline-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: statusFile) }
        let settings = "{\"statusLine\":{\"type\":\"command\",\"command\":\"cat > '\(statusFile.path)'\"}}"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
        process.arguments = ["-q", "/dev/null", executable, "--settings", settings, "--tools", "", "--model", "haiku", "ok"]
        process.currentDirectoryURL = ClaudeChat.blankDirectory
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return Result(limit: interactiveFree(executable)) }

        let screen = ScreenBuffer()
        output.fileHandleForReading.readabilityHandler = { handle in screen.append(handle.availableData) }
        defer {
            output.fileHandleForReading.readabilityHandler = nil
            process.terminate()
            // Le terminal virtuel ne transmet pas toujours l'arrêt à Claude Code lui-même.
            _ = Shell.run("/usr/bin/pkill", ["-f", statusFile.path])
        }

        var answeredTrust = false
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline, process.isRunning {
            Thread.sleep(forTimeInterval: 0.5)
            if let limit = parseStatusLine(statusFile) { return Result(limit: limit) }
            let text = screen.text
            // Premier lancement jamais fait (thème, connexion) : c'est à l'utilisateur de le faire.
            if text.contains("Choose the text style") || text.contains("Select login method") {
                return Result(limit: interactiveFree(executable), needsSetup: true)
            }
            // « Fais-tu confiance à ce dossier ? » pour le dossier vide de Lucarne : oui
            // (curseur sur « No, exit » par défaut, d'où la flèche vers le bas).
            if !answeredTrust, text.contains("trust this folder") {
                answeredTrust = true
                Thread.sleep(forTimeInterval: 0.5)
                input.fileHandleForWriting.write(Data("\u{1B}[B".utf8))
                Thread.sleep(forTimeInterval: 0.4)
                input.fileHandleForWriting.write(Data("\r".utf8))
            }
        }
        return Result(limit: interactiveFree(executable))
    }

    /// `{"rate_limits":{"five_hour":{"used_percentage":69,"resets_at":…},"seven_day":{…}}}`
    private static func parseStatusLine(_ file: URL) -> ClaudeOfficialLimit? {
        guard let data = try? Data(contentsOf: file),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let limits = object["rate_limits"] as? [String: Any],
              let five = limits["five_hour"] as? [String: Any],
              let percent = (five["used_percentage"] as? NSNumber)?.doubleValue,
              let resets = (five["resets_at"] as? NSNumber)?.doubleValue else { return nil }
        let week = limits["seven_day"] as? [String: Any]
        return ClaudeOfficialLimit(
            resetsAt: Date(timeIntervalSince1970: resets),
            status: percent >= 100 ? "rejected" : "allowed",
            fiveHourPercent: percent, percentMeasuredAt: Date(),
            weekPercent: (week?["used_percentage"] as? NSNumber)?.doubleValue,
            weekResetsAt: ((week?["resets_at"] as? NSNumber)?.doubleValue).map { Date(timeIntervalSince1970: $0) })
    }

    /// Repli sans mode interactif : `claude -p` donne l'heure officielle, pas le %.
    private static func interactiveFree(_ executable: String) -> ClaudeOfficialLimit? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["-p", "ok", "--output-format", "stream-json", "--verbose", "--tools", "",
                             "--no-session-persistence", "--model", "haiku"]
        process.currentDirectoryURL = ClaudeChat.blankDirectory
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        for line in data.split(separator: 0x0A) {
            if let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
               let limit = parse(object) { return limit }
        }
        return nil
    }

    /// `{"type":"rate_limit_event","rate_limit_info":{"status":…,"resetsAt":…,"rateLimitType":"five_hour"}}`
    static func parse(_ event: [String: Any]) -> ClaudeOfficialLimit? {
        guard event["type"] as? String == "rate_limit_event",
              let info = event["rate_limit_info"] as? [String: Any],
              info["rateLimitType"] as? String == "five_hour",
              let resets = (info["resetsAt"] as? NSNumber)?.doubleValue else { return nil }
        return ClaudeOfficialLimit(resetsAt: Date(timeIntervalSince1970: resets), status: info["status"] as? String ?? "allowed")
    }
}

/// Accumule la sortie du terminal virtuel ; `text` la renvoie sans codes de contrôle.
private final class ScreenBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock(); data.append(chunk); lock.unlock()
    }

    var text: String {
        lock.lock(); defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "\u{1B}\\[[0-9;?<>]*[A-Za-z]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }
}

// MARK: - Claude Code

/// Lit `~/.claude/projects/**/*.jsonl`. Les fichiers ne font que grandir, donc on
/// mémorise où on s'est arrêté dans chacun et on ne relit que la fin.
/// N'est utilisé que depuis la file `lucarne.usage`.
final class ClaudeScanner: @unchecked Sendable {
    static let blockDuration: TimeInterval = 5 * 3600
    private static let lookback: TimeInterval = 30 * 24 * 3600

    private struct Entry {
        let time: Date
        let tokens: Int
    }

    private var offsets: [String: UInt64] = [:]
    private var entries: [String: Entry] = [:]
    private let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private let assistantMarker = Data("\"type\":\"assistant\"".utf8)

    private var root: URL {
        if let custom = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !custom.isEmpty {
            return URL(fileURLWithPath: custom).appendingPathComponent("projects")
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
    }

    func scan(now: Date, official: ClaudeOfficialLimit? = nil) -> ClaudeUsage {
        let cutoff = now.addingTimeInterval(-Self.lookback)
        for file in jsonlFiles(under: root, modifiedAfter: cutoff) {
            readNewLines(of: file)
        }
        entries = entries.filter { $0.value.time >= cutoff }
        return summarize(now: now, official: official)
    }

    private func readNewLines(of file: URL) {
        let path = file.path
        guard let handle = try? FileHandle(forReadingFrom: file) else { return }
        defer { try? handle.close() }

        var offset = offsets[path] ?? 0
        let size = (try? handle.seekToEnd()) ?? 0
        if size < offset { offset = 0 } // fichier réécrit : on repart du début
        guard size > offset else { return }
        try? handle.seek(toOffset: offset)
        guard let data = try? handle.readToEnd(), !data.isEmpty else { return }

        // On ne traite que les lignes complètes ; la dernière peut être en cours d'écriture.
        guard let lastNewline = data.lastIndex(of: 0x0A) else { return }
        let complete = data[data.startIndex...lastNewline]
        offsets[path] = offset + UInt64(complete.count)

        for line in complete.split(separator: 0x0A) where line.range(of: assistantMarker) != nil {
            parse(line: Data(line))
        }
    }

    private func parse(line: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              object["type"] as? String == "assistant",
              let message = object["message"] as? [String: Any],
              let usage = message["usage"] as? [String: Any],
              let stamp = object["timestamp"] as? String,
              let time = isoFormatter.date(from: stamp) else { return }

        func count(_ key: String) -> Int { (usage[key] as? NSNumber)?.intValue ?? 0 }
        let tokens = count("input_tokens") + count("output_tokens")
            + count("cache_creation_input_tokens") + count("cache_read_input_tokens")
        guard tokens > 0 else { return }

        // Un même message peut apparaître plusieurs fois (reprise de session…).
        let messageID = message["id"] as? String ?? ""
        let requestID = object["requestId"] as? String ?? ""
        let key = messageID.isEmpty && requestID.isEmpty ? (object["uuid"] as? String ?? stamp) : "\(messageID):\(requestID)"
        entries[key] = Entry(time: time, tokens: tokens)
    }

    private func summarize(now: Date, official: ClaudeOfficialLimit?) -> ClaudeUsage {
        let sorted = entries.values.sorted { $0.time < $1.time }

        var blocks: [ClaudeBlock] = []
        for entry in sorted {
            if var block = blocks.last,
               entry.time < block.end,
               entry.time.timeIntervalSince(block.lastActivity) < Self.blockDuration {
                block.lastActivity = entry.time
                block.tokens += entry.tokens
                block.messages += 1
                blocks[blocks.count - 1] = block
            } else {
                let hour = (entry.time.timeIntervalSince1970 / 3600).rounded(.down) * 3600
                blocks.append(ClaudeBlock(start: Date(timeIntervalSince1970: hour), lastActivity: entry.time,
                                          tokens: entry.tokens, messages: 1))
            }
        }

        var usage = ClaudeUsage()
        if let last = blocks.last, now < last.end {
            usage.activeBlock = last
            blocks.removeLast()
        }

        // Heure officielle connue : la fenêtre en cours va de (réinitialisation − 5 h) à la réinitialisation.
        if let official, official.resetsAt > now, official.resetsAt.timeIntervalSince(now) <= Self.blockDuration {
            let start = official.resetsAt.addingTimeInterval(-Self.blockDuration)
            let inWindow = sorted.filter { $0.time >= start }
            usage.activeBlock = ClaudeBlock(start: start, lastActivity: inWindow.last?.time ?? now,
                                            tokens: inWindow.reduce(0) { $0 + $1.tokens }, messages: inWindow.count)
            usage.isOfficialWindow = true
            usage.limitStatus = official.status

            // Vrai % relevé : on le prolonge avec les tokens consommés depuis, au rythme
            // observé au moment du relevé (tokens de la fenêtre ÷ % officiel).
            if let percent = official.fiveHourPercent, let measured = official.percentMeasuredAt {
                let tokensAtMeasure = inWindow.filter { $0.time <= measured }.reduce(0) { $0 + $1.tokens }
                let tokensNow = usage.activeBlock?.tokens ?? 0
                var estimate = percent
                if percent > 0, tokensAtMeasure > 0, tokensNow > tokensAtMeasure {
                    estimate = Double(tokensNow) / (Double(tokensAtMeasure) / percent)
                }
                usage.officialPercent = min(max(percent, estimate), 100)
                usage.percentMeasuredAt = measured
                usage.weekPercent = official.weekPercent
                if usage.officialPercent ?? 0 >= 100 { usage.limitStatus = "rejected" }
            }
        }
        usage.referenceTokens = max(blocks.map(\.tokens).max() ?? 0, usage.activeBlock?.tokens ?? 0)

        let startOfDay = Calendar.current.startOfDay(for: now)
        let weekAgo = now.addingTimeInterval(-7 * 24 * 3600)
        usage.todayTokens = sorted.filter { $0.time >= startOfDay }.reduce(0) { $0 + $1.tokens }
        usage.weekTokens = sorted.filter { $0.time >= weekAgo }.reduce(0) { $0 + $1.tokens }
        usage.lastActivity = sorted.last?.time
        return usage
    }
}

// MARK: - Fichiers

private func modificationDate(_ url: URL) -> Date {
    (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
}

private func jsonlFiles(under root: URL, modifiedAfter cutoff: Date) -> [URL] {
    guard let enumerator = FileManager.default.enumerator(at: root,
                                                          includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                                                          options: [.skipsHiddenFiles]) else { return [] }
    var files: [URL] = []
    for case let url as URL in enumerator where url.pathExtension == "jsonl" {
        if modificationDate(url) >= cutoff { files.append(url) }
    }
    return files
}
