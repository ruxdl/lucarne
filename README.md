<p align="center">
  <img src="docs/icon.png" width="128" alt="Icône de Lucarne">
</p>

<h1 align="center">Lucarne</h1>

<p align="center">
  <strong>Ton encoche devient un poste de contrôle pour coder.</strong><br>
  Un terminal qui descend de l'encoche, tes serveurs de dev et Claude, à portée de souris.
</p>

<p align="center">
  <a href="https://github.com/ruxdl/lucarne/releases/latest/download/Lucarne.dmg"><b>⬇︎ Télécharger Lucarne pour Mac</b></a><br>
  <sub>macOS 14 ou plus récent · Apple silicon et Intel · gratuit et open source</sub>
</p>

<p align="center">
  <img src="docs/claude.png" width="820" alt="L'onglet Claude de Lucarne : les limites à gauche, le chat à droite">
</p>

## Ce que fait Lucarne

Survole l'encoche de ton MacBook : elle s'ouvre en un petit panneau avec trois onglets.

| | |
|---|---|
| **Terminal** | Ton vrai shell (zsh, avec ta config) qui descend de l'encoche avec <kbd>Ctrl</kbd> + <kbd>`</kbd>, depuis n'importe quelle app. La session continue de tourner quand l'encoche est fermée. |
| **Serveurs** | Tes serveurs de dev en marche : projet, framework, port et depuis quand. Un clic sur le port ouvre `localhost`, le bouton ■ arrête le serveur. |
| **Claude** | Ta fenêtre de 5 h de Claude Code (%, heure de réinitialisation, tokens) et un chat rapide avec Claude : discussion vierge, dans un projet, ou reprise d'une discussion existante. |

Encoche fermée, le pourcentage de ta fenêtre Claude reste affiché juste à côté.

**Pas d'encoche, sur un écran externe ?** Lucarne se range dans la barre des menus, à côté du Wi-Fi : un clic sur son icône (avec le %) ouvre le même panneau. C'est automatique, et réglable dans ⚙︎ › Afficher Lucarne (automatiquement, dans l'encoche ou dans la barre des menus).

<p align="center">
  <img src="docs/serveurs.png" width="820" alt="L'onglet Serveurs de Lucarne">
</p>

## Installation

1. **[Télécharge Lucarne.dmg](https://github.com/ruxdl/lucarne/releases/latest/download/Lucarne.dmg)**, ouvre-le et glisse **Lucarne** sur le dossier **Applications**.
2. Ouvre Lucarne depuis Applications. macOS affiche « Lucarne n'a pas été ouvert » : clique sur **Terminé**.<br>
   <sub>C'est normal : l'app n'est pas signée avec un compte développeur Apple payant.</sub>
3. Ouvre **Réglages Système › Confidentialité et sécurité**, descends tout en bas et clique sur **Ouvrir quand même** à côté de « Lucarne a été bloqué », puis confirme.
4. La fenêtre de bienvenue s'ouvre : active **Ouvrir au démarrage du Mac**. C'est tout !

> [!TIP]
> Tu es à l'aise avec le Terminal ? Remplace les étapes 2 et 3 par :
> ```bash
> xattr -dr com.apple.quarantine /Applications/Lucarne.app
> ```

<p align="center">
  <img src="docs/bienvenue.png" width="380" alt="La fenêtre de bienvenue de Lucarne et sa checklist de démarrage">
</p>

## Utilisation

| Geste | Effet |
|---|---|
| Survoler l'encoche | Elle s'ouvre, puis se referme quand la souris s'en va |
| Cliquer sur l'icône de la barre des menus | Ouvre ou ferme le panneau (mode barre des menus) |
| <kbd>Ctrl</kbd> + <kbd>`</kbd> | Ouvre le terminal prêt à taper, ou le referme |
| Cliquer dans le terminal ou le chat | Il garde le clavier, l'encoche reste ouverte |
| Cliquer ailleurs | L'encoche se referme et rend le clavier à l'app d'avant |
| ⚙︎ en haut à droite | Ouvrir au démarrage du Mac · Quitter Lucarne |
| Ouvrir Lucarne depuis Applications | Affiche la fenêtre de bienvenue |

Sur un clavier français, <kbd>`</kbd> est la touche à gauche de <kbd>Entrée</kbd>. Dans le chat, <kbd>Entrée</kbd> envoie et <kbd>⌥</kbd> + <kbd>Entrée</kbd> passe à la ligne.

## Le chat Claude

Le chat passe par [Claude Code](https://claude.com/claude-code) (le CLI `claude`) et ton abonnement Claude :

1. Installe Claude Code.
2. Connecte-le une fois : bouton **Se connecter** dans l'onglet Claude (ou `claude auth login` dans un terminal).

Le menu en haut du chat propose :

- **Discussion vierge** : une question libre, sans projet.
- **Dans un projet** : tes projets Claude Code récents. Claude peut **lire** les fichiers du projet pour répondre, mais ne peut rien modifier ni exécuter.
- **Reprendre une discussion** : Claude se souvient de tout, et tu continues dans une **copie** : la discussion d'origine n'est jamais modifiée.

Les messages du chat comptent dans tes limites Claude, comme le reste.

## Bon à savoir

- **Sans encoche**, Lucarne passe automatiquement dans la barre des menus (ou en petite pilule en haut de l'écran si tu choisis « Dans l'encoche »).
- **Confidentialité** : pas de compte, pas de suivi, tout reste sur ton Mac. L'onglet Claude lit les journaux locaux de Claude Code (`~/.claude`). Seul le chat envoie tes messages à Claude, via Claude Code.
- **Le vrai % de ton abonnement** (session de 5 h et semaine) : Lucarne lance Claude Code en coulisse, lui pose une question minuscule à Haiku sans aucun outil, et lit les chiffres officiels que Claude Code transmet à sa barre d'état. Aucun identifiant n'est lu. Un relevé a lieu seulement quand une fenêtre est déjà ouverte (au plus toutes les 15 min, ou à l'ouverture de l'onglet Claude) ; entre deux relevés, le % avance avec tes tokens. Chaque relevé compte un tout petit peu dans tes limites.
- **Pour ce vrai %**, lance `claude` une fois dans le Terminal (premier lancement de Claude Code : thème, connexion). Sans ça, Lucarne affiche une estimation (tes tokens comparés à ta plus grosse fenêtre de 5 h des 30 derniers jours) avec l'heure de réinitialisation officielle.
- **Serveurs de dev** : ce sont les processus à toi qui écoutent sur un port et ont été lancés depuis un dossier de ton compte (pas les apps). PostgreSQL, Redis, MongoDB, MySQL, Docker et Ollama sont toujours affichés.
- **VS Code** : <kbd>Ctrl</kbd> + <kbd>`</kbd> est pris par Lucarne partout, il n'ouvrira plus le terminal intégré de VS Code.
- **Désinstaller** : ⚙︎ › Quitter Lucarne, puis mets l'app à la corbeille. Si elle apparaît encore dans Réglages Système › Général › Ouverture, retire-la avec −.

## Compiler depuis les sources

Il faut macOS 14 ou plus récent et Xcode (ou les Command Line Tools).

```bash
git clone https://github.com/ruxdl/lucarne.git
cd lucarne
./scripts/build-app.sh
```

Le script compile Lucarne, l'installe dans `~/Applications` et la lance.

| Script | Rôle |
|---|---|
| `scripts/build-app.sh` | Compile et installe l'app (`--no-install` : compile seulement, dans `build/`) |
| `scripts/package.sh` | Crée `build/Lucarne.dmg`, universel (Apple silicon + Intel), prêt à partager |
| `scripts/make-icon.sh` | Redessine l'icône à partir de `scripts/make-icon.swift` |

<details>
<summary>Organisation du code</summary>

Tout est dans `Sources/Lucarne/` (Swift, SwiftUI et AppKit) :

| Fichier | Rôle |
|---|---|
| `NotchController.swift` | Le panneau de l'encoche : position, survol, focus clavier, onglets |
| `NotchView.swift` | La forme de l'encoche, l'indicateur fermé et la barre d'onglets |
| `TerminalSession.swift` | Le terminal, avec [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) |
| `HotKey.swift` | Le raccourci global <kbd>Ctrl</kbd> + <kbd>`</kbd>, quelle que soit la disposition du clavier |
| `DevServerStore.swift` | La détection des serveurs de dev (`lsof`, `ps`) |
| `UsageStore.swift` | La lecture des limites Claude Code dans `~/.claude/projects` |
| `ClaudeChat.swift` | Le chat, via `claude -p` en streaming, et la liste des projets |
| `WelcomeWindow.swift` | La fenêtre de bienvenue |
| `LoginItem.swift` | L'ouverture au démarrage du Mac |

Les données se mettent à jour toutes les 60 s pour l'indicateur Claude, toutes les 10 s quand l'onglet Claude est ouvert, et toutes les 2 s quand l'onglet Serveurs est ouvert.

</details>

## Licence

[MIT](LICENSE). Le terminal utilise [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm), sous licence MIT.
