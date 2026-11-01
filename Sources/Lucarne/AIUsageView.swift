import SwiftUI

/// Onglet Claude : les limites à gauche, le chat rapide à droite.
struct AIUsageView: View {
    @ObservedObject var usage: UsageStore
    @ObservedObject var chat: ClaudeChat
    let onLogin: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            UsageColumn(usage: usage)
                .frame(width: 236)
            ClaudeChatView(chat: chat, onLogin: onLogin)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.white)
    }
}

private struct UsageColumn: View {
    @ObservedObject var usage: UsageStore

    private var claude: ClaudeUsage { usage.claude }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Ring(progress: claude.blockPercent ?? 0, color: .claude,
                     label: claude.blockPercent.map { "\(Int(($0 * 100).rounded())) %" } ?? "0 %",
                     caption: "5 h", size: 66, lineWidth: 6)
                    .help(claude.officialPercent != nil
                          ? "Vrai % de ton abonnement, relevé auprès de Claude Code puis ajusté avec les tokens consommés depuis."
                          : "Estimation : la fenêtre en cours comparée à ta plus grosse fenêtre de 5 h des 30 derniers jours (\(Format.tokens(claude.referenceTokens))).")
                VStack(alignment: .leading, spacing: 2) {
                    if let block = claude.activeBlock {
                        Text(claude.isOfficialWindow ? "Réinitialisation · officielle" : "Réinitialisation · estimée")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.55))
                            .help(claude.isOfficialWindow
                                  ? "Heure renvoyée par Claude lui-même."
                                  : "Calculée depuis tes journaux ; elle devient officielle dès la prochaine réponse de Claude.")
                        Text(Format.clock(block.end))
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("dans \(Format.duration(until: block.end))")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.55))
                    } else {
                        Text(usage.hasLoaded ? "Aucune fenêtre" : "Lecture…")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Elle démarrera à ton prochain message.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.55))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if claude.activeBlock != nil {
                Group {
                    if let measured = claude.percentMeasuredAt {
                        Label("% officiel · relevé \(Format.relative(measured))", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(Color.green.opacity(0.85))
                    } else if usage.needsClaudeSetup {
                        Label("% estimé · lance « claude » une fois dans le Terminal pour le vrai %", systemImage: "info.circle")
                            .foregroundStyle(.white.opacity(0.5))
                    } else {
                        Label("% estimé · relevé du vrai % en cours…", systemImage: "hourglass")
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                .font(.system(size: 10.5))
                .fixedSize(horizontal: false, vertical: true)
            }

            if claude.isNearLimit {
                Label(claude.limitStatus == "rejected" ? "Limite atteinte" : "Limite bientôt atteinte",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.orange)
            }

            if let block = claude.activeBlock {
                VStack(alignment: .leading, spacing: 4) {
                    TimeBar(start: block.start, end: block.end)
                    Text("\(Format.clock(block.start)) → \(Format.clock(block.end))")
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.4))
                }
            }

            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    StatTile(label: "Tokens fenêtre", value: Format.tokens(claude.activeBlock?.tokens ?? 0))
                    StatTile(label: "Messages", value: "\(claude.activeBlock?.messages ?? 0)")
                }
                GridRow {
                    StatTile(label: "Aujourd'hui", value: Format.tokens(claude.todayTokens))
                    if let week = claude.weekPercent {
                        StatTile(label: "Semaine (officiel)", value: "\(Int(week.rounded())) %")
                    } else {
                        StatTile(label: "7 jours", value: Format.tokens(claude.weekTokens))
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.06)))
    }
}

// MARK: - Éléments

/// Temps écoulé dans la fenêtre de 5 h.
private struct TimeBar: View {
    let start: Date
    let end: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let total = end.timeIntervalSince(start)
            let elapsed = min(max(context.date.timeIntervalSince(start) / total, 0), 1)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.1))
                    Capsule().fill(.white.opacity(0.55)).frame(width: geometry.size.width * elapsed)
                }
            }
            .frame(height: 4)
        }
    }
}

private struct Ring: View {
    let progress: Double
    let color: Color
    let label: String
    let caption: String
    var size: CGFloat = 88
    var lineWidth: CGFloat = 8

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.1), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(progress, 1)))
                .stroke(progress > 0.85 ? Color.red : color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(label)
                    .font(.system(size: size * 0.2, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(caption)
                    .font(.system(size: size * 0.12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.5), value: progress)
    }
}

private struct StatTile: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.06)))
    }
}

enum Format {
    static func tokens(_ value: Int) -> String {
        let number: String
        switch value {
        case 1_000_000...: number = String(format: "%.1f M", Double(value) / 1_000_000)
        case 1_000...: number = String(format: "%.0f k", Double(value) / 1_000)
        default: number = "\(value)"
        }
        return number.replacingOccurrences(of: ".", with: ",")
    }

    static func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    static func clock(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "fr_FR")))
    }

    /// « 3 h 12 min », « 45 min », « 2 j 4 h ».
    static func duration(until date: Date) -> String {
        duration(seconds: max(date.timeIntervalSinceNow, 0))
    }

    static func duration(seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        let days = minutes / (24 * 60), hours = (minutes / 60) % 24, rest = minutes % 60
        if days > 0 { return hours > 0 ? "\(days) j \(hours) h" : "\(days) j" }
        if hours > 0 { return rest > 0 ? "\(hours) h \(rest) min" : "\(hours) h" }
        return minutes > 0 ? "\(minutes) min" : "moins d'1 min"
    }
}
