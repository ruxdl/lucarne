import AppKit
import SwiftTerm
import SwiftUI

/// Un vrai shell (ton zsh, avec ta config) qui tourne en continu, même
/// quand l'encoche est fermée : on retrouve la session là où on l'a laissée.
@MainActor
final class TerminalSession: NSObject {
    let view: LocalProcessTerminalView

    override init() {
        view = LocalProcessTerminalView(frame: CGRect(x: 0, y: 0, width: 660, height: 320))
        super.init()
        view.processDelegate = self
        view.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        view.nativeBackgroundColor = .black
        view.nativeForegroundColor = NSColor(white: 0.92, alpha: 1)
        view.caretColor = NSColor(white: 0.85, alpha: 1)
        // Indispensable sur un clavier français : Option sert à taper | { } [ ] ~ …
        view.optionAsMetaKey = false
        startShell()
    }

    private func startShell() {
        let shell = Shell.loginShell
        var environment = Terminal.getEnvironmentVariables(termName: "xterm-256color")
        environment.append("TERM_PROGRAM=Lucarne")
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            environment.append("PATH=\(path)")
        }
        // argv[0] préfixé par « - » : le shell se lance en shell de connexion
        // et lit .zprofile / .zshrc, comme dans Terminal.
        view.startProcess(executable: shell, args: [], environment: environment,
                          execName: "-" + (shell as NSString).lastPathComponent,
                          currentDirectory: NSHomeDirectory())
    }

    /// Tape une commande dans le terminal et l'exécute.
    func run(_ command: String) {
        view.send(txt: command + "\r")
    }
}

extension TerminalSession: LocalProcessTerminalViewDelegate {
    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        // Après un `exit`, on relance un shell neuf plutôt que de laisser un terminal mort.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.view.feed(text: "\u{1b}c") // RIS : remise à zéro de l'écran
            self.startShell()
        }
    }
}

struct TerminalContainer: NSViewRepresentable {
    let session: TerminalSession

    func makeNSView(context: Context) -> LocalProcessTerminalView {
        session.view
    }

    func updateNSView(_ nsView: LocalProcessTerminalView, context: Context) {}
}
