<p align="center">
  <img src="docs/icon.png" width="128" alt="Icône de Lucarne">
</p>

<h1 align="center">Lucarne</h1>

<p align="center">
  <strong>L'encoche de ton MacBook devient un poste de contrôle pour coder.</strong><br>
  <a href="https://github.com/ruxdl/lucarne/releases/latest/download/Lucarne.dmg"><b>⬇︎ Télécharger pour Mac</b></a> · macOS 14+ · Apple silicon et Intel · gratuit
</p>

<p align="center">
  <img src="docs/claude.png" width="760" alt="L'onglet Claude de Lucarne">
</p>

## Ce que fait Lucarne

Survole l'encoche : elle s'ouvre en un panneau à trois onglets.

- **Terminal** : ton vrai shell, qui descend de l'encoche avec <kbd>Ctrl</kbd> + <kbd>`</kbd> depuis n'importe quelle app.
- **Serveurs** : tes serveurs de dev en marche (projet, framework, port). Un clic ouvre `localhost`, ■ l'arrête.
- **Claude** : le % de ta fenêtre de 5 h de Claude Code, et un chat rapide avec Claude.

Sans encoche (écran externe), Lucarne se range dans la barre des menus.

## Installation

1. Télécharge **[Lucarne.dmg](https://github.com/ruxdl/lucarne/releases/latest/download/Lucarne.dmg)** et glisse l'app dans **Applications**.
2. L'app n'est pas signée : au premier lancement, va dans **Réglages Système › Confidentialité et sécurité** et clique sur **Ouvrir quand même**.<br>
   Ou en une ligne : `xattr -dr com.apple.quarantine /Applications/Lucarne.app`
3. Dans la fenêtre de bienvenue, active **Ouvrir au démarrage du Mac**.

Le chat demande [Claude Code](https://claude.com/claude-code) installé et connecté (`claude auth login`).

## Bon à savoir

- Pas de compte ni de suivi : tout reste sur ton Mac. L'onglet Claude lit les journaux locaux de Claude Code (`~/.claude`).
- <kbd>Ctrl</kbd> + <kbd>`</kbd> est capté partout : il n'ouvre plus le terminal intégré de VS Code.
- Désinstaller : ⚙︎ › Quitter Lucarne, puis mettre l'app à la corbeille.

## Compiler depuis les sources

```bash
git clone https://github.com/ruxdl/lucarne.git && cd lucarne
./scripts/build-app.sh     # compile, installe dans ~/Applications et lance
./scripts/package.sh       # crée build/Lucarne.dmg (universel)
```

Code Swift/SwiftUI dans `Sources/Lucarne/` ; terminal basé sur [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm).

## Licence

[MIT](LICENSE)
