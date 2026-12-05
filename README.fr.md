<div align="center">

# ▲ gitpush

**Tout votre workflow Git en une commande guidée.**
Branche → commit → push → pull request → merge → tag → nettoyage.

[![CI](https://github.com/j-ned/gitpush-auto/actions/workflows/ci.yml/badge.svg)](https://github.com/j-ned/gitpush-auto/actions/workflows/ci.yml)
![Version](https://img.shields.io/badge/version-3.0.2-8bd17c)
![Bash 3.2+](https://img.shields.io/badge/bash-3.2%2B-61afef)
![macOS · Linux · WSL](https://img.shields.io/badge/macOS%20·%20Linux%20·%20WSL-supported-c678dd)
[![Licence : MIT](https://img.shields.io/badge/licence-MIT-f0c674)](LICENSE)

[English](README.md) · **Français**

<img src="assets/new-branch-fr.png" alt="gitpush crée une branche feature, committe et pousse" width="760">

</div>

---

## Pourquoi

Vous connaissez Git. Vous tapez pourtant les dix mêmes commandes chaque jour, et de temps en
temps vous partez de la mauvaise base, poussez sur `main` par erreur ou oubliez de supprimer une
branche fusionnée.

`gitpush` pose quelques questions courtes et lance les bonnes commandes à votre place, **en
affichant chacune d'elles**. Pas de fichier de config, pas de démon : un seul script Bash, lisible
en un après-midi.

## Fonctionnalités

- **Des branches propres** : choisissez un type (`feature`, `fix`, `hotfix`, `refactor`, `perf`,
  `docs`, `test`, `chore`, `release`) et tapez un nom en clair : `Mode sombre` → `feature/mode-sombre`.
  Toujours créées depuis la base **fraîchement récupérée**.
- **Conventional Commits** offerts : `ajoute le toggle` sur `feature/…` devient `feat: ajoute le toggle`.
  Un message qui a déjà un type reste intact.
- **Un push qui se rattrape** : si la branche distante a avancé, gitpush propose de rebaser puis de repousser.
- **Pull requests** via la [GitHub CLI](https://cli.github.com) (titre pré-rempli, option brouillon),
  et détection d'une PR déjà ouverte.
- **Le merge à votre façon** : commit de merge ou squash. Un conflit s'arrête proprement, annulable en une touche.
- **Tags de version** : le prochain semver est proposé depuis le dernier tag (`v1.4.2` → `v1.4.3` / `v1.5.0` / `v2.0.0`).
- **Nettoyage** : suppression de la branche en local et sur le remote en une réponse.
- **Compatible Git Flow** : branchez depuis `develop`, ou laissez gitpush la créer.
- **`--dry-run`** : toutes les commandes Git affichées, rien de modifié.
- **Français & English** : suit la langue de votre système.
- **Sûr par conception** : aucune saisie ne passe par `eval`, jamais de commit direct sur la
  branche principale, jamais de force-push.

<div align="center">
<img src="assets/ship.png" alt="gitpush squashe une branche, crée le tag v1.5.0 et supprime la branche" width="760">
</div>

## Installation

Il faut **Git ≥ 2.23** et **Bash ≥ 3.2** (celui fourni avec macOS convient).

```bash
mkdir -p ~/.local/bin
curl -fsSL https://raw.githubusercontent.com/j-ned/gitpush-auto/main/git-push.sh -o ~/.local/bin/gitpush
chmod +x ~/.local/bin/gitpush
```

Vérifiez que `~/.local/bin` est dans votre `PATH` (ajoutez `export PATH="$HOME/.local/bin:$PATH"`
à `~/.zshrc` ou `~/.bashrc`), puis lancez `gitpush --version`.

<details>
<summary>Autres options : clone + alias, Windows</summary>

**Clone et alias** (mise à jour par `git pull`) :

```bash
git clone https://github.com/j-ned/gitpush-auto.git ~/.gitpush
echo 'alias gitpush="$HOME/.gitpush/git-push.sh"' >> ~/.zshrc   # ou ~/.bashrc
```

**Windows** : utilisez [WSL](https://learn.microsoft.com/fr-fr/windows/wsl/install) ou Git Bash et suivez les étapes ci-dessus.

</details>

Optionnel : installez la [GitHub CLI](https://cli.github.com) et lancez `gh auth login` pour ouvrir des pull requests depuis gitpush.

## Utilisation

Lancez-le n'importe où dans un dépôt :

```bash
gitpush
```

| Où vous êtes | Ce que propose gitpush |
| --- | --- |
| Sur `main` / `master` | Nouvelle branche depuis `main`, depuis `develop`, ou création de `develop` |
| Sur une autre branche | Continuer dessus, ou démarrer une nouvelle branche |

Ensuite, étape par étape : commit (tout, l'index seulement, ou remisage) → push → pull request →
merge (commit de merge / squash / pas maintenant) → tag de version → suppression de la branche.
Chaque étape peut être sautée.

### Options

| Option | Description |
| --- | --- |
| `-m, --message <msg>` | Message de commit (saute la question) |
| `-n, --dry-run` | Affiche chaque commande Git sans l'exécuter |
| `--lang <fr\|en>` | Langue de l'interface (par défaut : selon `LANG`) |
| `--no-conventional` | Ne pas ajouter de préfixe Conventional Commits |
| `--no-logs` | Ne pas écrire le fichier de log |
| `--no-color` | Désactiver les couleurs (`NO_COLOR` est aussi respecté) |
| `-V, --version` | Afficher la version |
| `-h, --help` | Afficher l'aide |

### Variables d'environnement

| Variable | Défaut | Rôle |
| --- | --- | --- |
| `GITPUSH_LANG` | selon `LANG` | `fr` ou `en` |
| `GITPUSH_REMOTE` | `origin` | Remote utilisé pour fetch et push |
| `GITPUSH_MAIN` | détectée | Branche principale, si la détection se trompe |
| `GITPUSH_CONVENTIONAL` | `1` | `0` pour laisser les messages intacts |
| `GITPUSH_NO_LOGS` | non défini | `1` pour désactiver les logs |
| `GITPUSH_LOG_FILE` | `~/.local/state/gitpush/gitpush.log` | Emplacement du log |

### Dry run

`--dry-run` lance quand même `git fetch` (qui ne met à jour que les références distantes) pour que
ce que vous voyez corresponde à ce qui se passerait vraiment. Tout le reste est affiché, pas exécuté.

## FAQ

<details>
<summary>Est-ce qu'il force-push ou réécrit un historique partagé ?</summary>

Non. Il pousse avec un simple `git push`. Si le push est refusé, il propose `git pull --rebase`
sur **votre** branche, et seulement si vous dites oui.
</details>

<details>
<summary>Que se passe-t-il en cas de conflit ?</summary>

gitpush s'arrête et liste les fichiers en conflit. Choisissez *le résoudre moi-même* (vous restez
au milieu du merge, avec les instructions) ou *annuler* : le merge est défait et vous revenez sur
votre branche, rien n'est poussé.
</details>

<details>
<summary>Pourquoi <code>git branch -D</code> après un squash ?</summary>

Un squash écrit de nouveaux commits : Git ne voit donc pas la branche comme fusionnée. gitpush
n'utilise `-D` qu'une fois le commit squashé poussé ; sinon il utilise le `-d` prudent.
</details>

<details>
<summary>J'utilisais <code>git-push-en.sh</code>. Mon alias va-t-il casser ?</summary>

Non. `git-push-en.sh` existe toujours et lance `git-push.sh` en anglais. Si vous n'aviez
téléchargé que ce fichier, téléchargez aussi `git-push.sh` à côté.
</details>

<details>
<summary>Quoi de neuf en 3.0 ?</summary>

Un seul script pour les deux langues, plus de `eval` (un message de commit ne peut plus exécuter
de commande), correction des flux « nouvelle branche depuis une autre base » et du merge local,
Conventional Commits, suggestion de tag semver, rattrapage du push, dry-run honnête, une suite de
tests et une CI sur Linux et macOS (bash 3.2). Les logs passent de `~/.gitpush.log` à
`~/.local/state/gitpush/gitpush.log`.
</details>

## Développement

```bash
tests/run.sh                        # tests de bout en bout sur des dépôts jetables
BASH_BIN=/bin/bash tests/run.sh     # idem, sous le bash 3.2 de macOS
shellcheck -x git-push.sh tests/run.sh
python3 tools/screenshots.py        # régénère assets/ depuis de vrais runs (Chrome requis)
```

Issues et pull requests bienvenues : lancez les tests et ShellCheck avant.

## Licence

[MIT](LICENSE)
