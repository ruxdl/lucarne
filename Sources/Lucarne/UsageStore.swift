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

struct ClaudeUsage {
    var activeBlock: ClaudeBlock?
    /// La plus grosse fenêtre terminée sur les 30 derniers jours : sert de repère pour le %.
    var referenceTokens: Int = 0
    var todayTokens: Int = 0
    var weekTokens: Int = 0
    var lastActivity: Date?

    var blockPercent: Double? {
        guard let block = activeBlock, referenceTokens > 0 else { return nil }
        return min(Double(block.tokens) / Double(referenceTokens), 1)
    }
}

@MainActor
final class UsageStore: ObservableObject {
    @Published private(set) var claude = ClaudeUsage()
    @Published private(set) var hasLoaded = false

    private let queue = DispatchQueue(label: "lucarne.usage", qos: .utility)
    private let claudeScanner = ClaudeScanner()
    private var isRefreshing = false

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        let scanner = claudeScanner
        queue.async {
            let now = Date()
            let claude = scanner.scan(now: now)
            DispatchQueue.main.async {
                self.claude = claude
                self.hasLoaded = true
                self.isRefreshing = false
            }
        }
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

    func scan(now: Date) -> ClaudeUsage {
        let cutoff = now.addingTimeInterval(-Self.lookback)
        for file in jsonlFiles(under: root, modifiedAfter: cutoff) {
            readNewLines(of: file)
        }
        entries = entries.filter { $0.value.time >= cutoff }
        return summarize(now: now)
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

    private func summarize(now: Date) -> ClaudeUsage {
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
