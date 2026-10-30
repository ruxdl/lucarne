import AppKit

/// Un processus à toi qui écoute sur un port TCP et qu'on a lancé depuis un projet.
struct DevServer: Identifiable, Equatable {
    let pid: Int32
    let processName: String
    let ports: [Int]
    let directory: String?
    let commandLine: String
    let startedAt: Date?

    var id: Int32 { pid }

    var project: String {
        guard let directory, directory != "/" else { return kind }
        return (directory as NSString).lastPathComponent
    }

    var shortDirectory: String? {
        guard let directory else { return nil }
        let home = NSHomeDirectory()
        return directory.hasPrefix(home) ? "~" + directory.dropFirst(home.count) : directory
    }

    /// Le framework deviné à partir de la ligne de commande.
    var kind: String {
        let line = commandLine.lowercased()
        let rules: [(String, String)] = [
            ("next", "Next.js"), ("vite", "Vite"), ("astro", "Astro"), ("nuxt", "Nuxt"),
            ("remix", "Remix"), ("svelte-kit", "SvelteKit"), ("react-scripts", "React"),
            ("storybook", "Storybook"), ("expo", "Expo"), ("webpack", "Webpack"),
            ("manage.py runserver", "Django"), ("uvicorn", "Uvicorn"), ("gunicorn", "Gunicorn"),
            ("flask", "Flask"), ("streamlit", "Streamlit"), ("jupyter", "Jupyter"),
            ("http.server", "Python http.server"), ("rails", "Rails"), ("puma", "Rails"),
            ("hugo", "Hugo"), ("jekyll", "Jekyll"), ("php", "PHP"),
            ("postgres", "PostgreSQL"), ("redis-server", "Redis"), ("mongod", "MongoDB"),
            ("mysqld", "MySQL"), ("com.docker", "Docker"), ("ollama", "Ollama"),
        ]
        for (needle, name) in rules where line.contains(needle) { return name }
        return processName.prefix(1).uppercased() + processName.dropFirst()
    }

    func url(port: Int) -> URL? { URL(string: "http://localhost:\(port)") }
}

@MainActor
final class DevServerStore: ObservableObject {
    @Published private(set) var servers: [DevServer] = []
    @Published private(set) var hasLoaded = false

    private let queue = DispatchQueue(label: "lucarne.devservers", qos: .utility)
    private var isRefreshing = false

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        queue.async {
            let servers = DevServerScanner.scan()
            DispatchQueue.main.async {
                if servers != self.servers { self.servers = servers }
                self.hasLoaded = true
                self.isRefreshing = false
            }
        }
    }

    func open(_ server: DevServer, port: Int? = nil) {
        guard let port = port ?? server.ports.first, let url = server.url(port: port) else { return }
        NSWorkspace.shared.open(url)
    }

    /// Arrête proprement (SIGTERM), comme un Ctrl+C.
    func stop(_ server: DevServer) {
        kill(server.pid, SIGTERM)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.refresh() }
    }
}

/// Trouve les serveurs de dev avec `lsof` et `ps`, sans aucune autorisation spéciale.
enum DevServerScanner {
    /// Services utiles même lancés hors d'un projet (Homebrew, Docker…).
    private static let knownServices = ["postgres", "redis-server", "mongod", "mysqld", "com.docker.backend", "ollama"]

    static func scan() -> [DevServer] {
        // 1. Les processus à toi qui écoutent sur un port TCP.
        let listening = Shell.run("/usr/sbin/lsof", ["-nP", "-a", "-iTCP", "-sTCP:LISTEN", "-u", "\(getuid())", "-F", "pcn"])
        var names: [Int32: String] = [:]
        var ports: [Int32: Set<Int>] = [:]
        var pid: Int32 = 0
        for line in listening.split(separator: "\n") {
            guard let tag = line.first else { continue }
            let value = String(line.dropFirst())
            switch tag {
            case "p": pid = Int32(value) ?? 0
            case "c": names[pid] = value
            case "n":
                if let colon = value.lastIndex(of: ":"), let port = Int(value[value.index(after: colon)...]) {
                    ports[pid, default: []].insert(port)
                }
            default: break
            }
        }
        ports[getpid()] = nil
        guard !ports.isEmpty else { return [] }
        let pidList = ports.keys.map(String.init).joined(separator: ",")

        // 2. Leur dossier de travail : un serveur lancé depuis un terminal tourne dans
        //    son projet, une app lancée par macOS tourne dans « / ».
        var directories: [Int32: String] = [:]
        for line in Shell.run("/usr/sbin/lsof", ["-a", "-p", pidList, "-d", "cwd", "-F", "pn"]).split(separator: "\n") {
            if line.hasPrefix("p") { pid = Int32(line.dropFirst()) ?? 0 }
            if line.hasPrefix("n") { directories[pid] = String(line.dropFirst()) }
        }

        // 3. Exécutable, durée de fonctionnement et ligne de commande complète.
        var executables: [Int32: String] = [:]
        var startDates: [Int32: Date] = [:]
        for line in Shell.run("/bin/ps", ["-o", "pid=,etime=,comm=", "-p", pidList]).split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3, let id = Int32(parts[0]) else { continue }
            if let seconds = elapsedSeconds(String(parts[1])) { startDates[id] = Date().addingTimeInterval(-seconds) }
            executables[id] = String(parts[2])
        }
        var commandLines: [Int32: String] = [:]
        for line in Shell.run("/bin/ps", ["-o", "pid=,args=", "-p", pidList]).split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard parts.count == 2, let id = Int32(parts[0]) else { continue }
            commandLines[id] = String(parts[1])
        }

        let home = NSHomeDirectory()
        return ports.compactMap { pid, portSet -> DevServer? in
            let name = names[pid] ?? "?"
            let executable = executables[pid] ?? ""
            let directory = directories[pid]
            let commandLine = commandLines[pid] ?? name

            let isKnownService = knownServices.contains { name.hasPrefix($0) || executable.contains($0) }
            let startedFromProject = directory.map {
                $0.hasPrefix(home + "/") && !$0.hasPrefix(home + "/Library/")
            } ?? false
            // Les apps (MATLAB, Figma…) peuvent avoir un dossier de projet sans être des serveurs de dev.
            let isAppBundle = executable.contains(".app/")
            guard isKnownService || (startedFromProject && !isAppBundle) else { return nil }

            return DevServer(pid: pid, processName: name, ports: portSet.sorted(), directory: directory,
                             commandLine: commandLine, startedAt: startDates[pid])
        }
        .sorted { ($0.ports.first ?? 0) < ($1.ports.first ?? 0) }
    }

    /// `ps -o etime` : [[jj-]hh:]mm:ss
    private static func elapsedSeconds(_ text: String) -> TimeInterval? {
        var days = 0.0
        var clock = Substring(text)
        if let dash = text.firstIndex(of: "-") {
            days = Double(text[..<dash]) ?? 0
            clock = text[text.index(after: dash)...]
        }
        let units = clock.split(separator: ":").compactMap { Double($0) }
        guard !units.isEmpty else { return nil }
        return units.reduce(0) { $0 * 60 + $1 } + days * 86_400
    }
}
