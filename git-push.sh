#!/usr/bin/env bash
#
# gitpush — your whole Git workflow in one guided command:
#   branch → commit → push → pull request → merge → tag → cleanup
#
# Requires bash ≥ 3.2 and git ≥ 2.23. GitHub CLI (gh) is optional (pull requests).
# https://github.com/j-ned/gitpush-auto · MIT License

set -euo pipefail

VERSION="3.0.1"
BRANCH_TYPES="feature fix hotfix refactor perf docs test chore release"

# ---------- settings (flags > environment > defaults) ----------

DRY_RUN=0
USE_COLOR=1
SHOW_HELP=0
LOGS=1
if [[ -n ${GITPUSH_NO_LOGS:-} ]]; then LOGS=0; fi
UI_LANG=""
MESSAGE_ARG=""
REMOTE=${GITPUSH_REMOTE:-origin}
CONVENTIONAL=${GITPUSH_CONVENTIONAL:-1}
LOG_FILE=${GITPUSH_LOG_FILE:-${XDG_STATE_HOME:-$HOME/.local/state}/gitpush/gitpush.log}

# Workflow state, filled in as the user answers.
CURRENT="" DEFAULT_BRANCH="" WORK_BRANCH="" BASE_BRANCH="" TARGET_BRANCH=""
MERGE_MODE="" PR_URL=""

C_RESET="" C_BOLD="" C_DIM="" C_RED="" C_GREEN="" C_YELLOW="" C_BLUE="" C_MAGENTA="" C_CYAN=""

# ---------- i18n ----------

detect_lang() {
  case ${GITPUSH_LANG:-${LC_ALL:-${LC_MESSAGES:-${LANG:-en}}}} in
    fr*) printf 'fr' ;;
    *) printf 'en' ;;
  esac
}

# t <key> [args...] — translated message; {1}, {2}… are replaced by args.
t() {
  local key=$1 s i=1 arg
  shift
  if [[ $UI_LANG == fr ]]; then s=$(msg_fr "$key"); else s=$(msg_en "$key"); fi
  for arg in "$@"; do
    if [[ $s == *"{$i}"* ]]; then s="${s%%"{$i}"*}${arg}${s#*"{$i}"}"; fi
    i=$((i + 1))
  done
  printf '%s' "$s"
}

msg_en() {
  case $1 in
    tagline) echo 'your whole Git workflow in one guided command' ;;
    usage) echo 'Usage' ;;
    options) echo 'Options' ;;
    environment) echo 'Environment' ;;
    h_message) echo 'commit message (skips the prompt)' ;;
    h_dry_run) echo 'show every Git command without running it' ;;
    h_lang) echo 'interface language (default: from LANG)' ;;
    h_no_conv) echo 'do not add a Conventional Commits prefix' ;;
    h_no_logs) echo 'do not write the log file' ;;
    h_no_color) echo 'disable colors (NO_COLOR is honored too)' ;;
    h_version) echo 'print the version' ;;
    h_help) echo 'print this help' ;;
    unknown_option) echo 'Unknown option: {1}' ;;
    missing_value) echo 'Option {1} needs a value.' ;;
    bad_lang) echo 'Unsupported language: {1} (use fr or en).' ;;
    see_help) echo 'Run gitpush --help for usage.' ;;
    need_git) echo 'Git is not installed or not in PATH.' ;;
    git_too_old) echo 'Git {1} is too old: gitpush needs Git 2.23 or newer.' ;;
    not_repo) echo 'Not a Git repository. Run gitpush from inside a project.' ;;
    no_commit) echo 'This repository has no commit yet. Make a first commit, then run gitpush.' ;;
    detached) echo 'HEAD is detached. Switch to a branch first (git switch <branch>).' ;;
    no_remote) echo 'No remote named "{1}". Add one with: git remote add {1} <url>' ;;
    op_in_progress) echo 'A merge or rebase is in progress. Finish or abort it first.' ;;
    repo) echo 'repo' ;;
    branch) echo 'branch' ;;
    dry_run_on) echo 'Dry run: commands are shown, nothing is changed.' ;;
    fetch_failed) echo 'Cannot reach "{1}". Check your network and credentials (git remote -v).' ;;
    q_what_to_do) echo 'What do you want to do?' ;;
    opt_continue) echo 'Continue on {1}' ;;
    opt_new_from) echo 'New branch from {1}' ;;
    opt_setup_develop) echo 'Set up a develop branch (Git Flow), then branch from it' ;;
    opt_quit) echo 'Quit' ;;
    invalid_choice) echo 'Type a number between 1 and {1}.' ;;
    invalid_yes_no) echo 'Answer y or n.' ;;
    input_closed) echo 'Input closed: aborting.' ;;
    default_hint) echo 'Enter = {1}' ;;
    aborted) echo 'Aborted.' ;;
    bye) echo 'Nothing changed. Bye!' ;;
    q_branch_type) echo 'Branch type' ;;
    type_feature) echo 'new feature' ;;
    type_fix) echo 'bug fix' ;;
    type_hotfix) echo 'urgent production fix' ;;
    type_refactor) echo 'code change, same behavior' ;;
    type_perf) echo 'performance' ;;
    type_docs) echo 'documentation' ;;
    type_test) echo 'tests' ;;
    type_chore) echo 'maintenance, dependencies' ;;
    type_release) echo 'release preparation' ;;
    q_branch_name) echo 'Branch name (free text, it will be slugified)' ;;
    name_empty) echo 'The name needs at least one letter or digit.' ;;
    name_invalid) echo '"{1}" is not a valid branch name.' ;;
    branch_exists) echo 'Branch {1} already exists. Pick another name.' ;;
    branch_created) echo 'Created {1} from {2}' ;;
    switch_failed) echo 'Git refused to switch branch (see the message above). Nothing was lost.' ;;
    develop_created) echo 'Created and pushed {1}' ;;
    no_changes) echo 'No local changes.' ;;
    local_changes) echo 'Local changes' ;;
    q_changes) echo 'What should I do with them?' ;;
    opt_commit_all) echo 'Commit everything' ;;
    opt_commit_staged) echo 'Commit staged changes only' ;;
    opt_stash) echo 'Stash them (keep them aside, no commit)' ;;
    stashed) echo 'Changes stashed. Get them back with: git stash pop' ;;
    q_commit_message) echo 'Commit message' ;;
    message_empty) echo 'The commit message cannot be empty.' ;;
    committed) echo 'Committed {1}' ;;
    commit_failed) echo 'Commit failed (a hook may have rejected it, see above).' ;;
    up_to_date) echo '{1} is already up to date on the remote.' ;;
    pushed) echo 'Pushed {1} to {2}' ;;
    push_failed) echo 'Push to "{1}" failed (see the message above).' ;;
    q_rebase) echo 'The remote branch has commits you do not have. Rebase onto them and push again?' ;;
    rebase_failed) echo 'Rebase failed. Fix it, then run: git rebase --continue (or --abort).' ;;
    q_target) echo 'Target branch for the pull request / merge' ;;
    target) echo 'Target: {1}' ;;
    gh_missing) echo 'Install GitHub CLI (https://cli.github.com) to open pull requests from here.' ;;
    pr_exists) echo 'Pull request already open: {1}' ;;
    q_open_pr) echo 'Open a pull request into {1}?' ;;
    q_pr_title) echo 'Pull request title' ;;
    q_pr_body) echo 'Description (optional)' ;;
    q_draft) echo 'Open it as a draft?' ;;
    pr_created) echo 'Pull request opened.' ;;
    pr_failed) echo 'Could not open the pull request (see above). Continuing.' ;;
    q_merge) echo 'Merge {1} into {2} now?' ;;
    opt_merge_commit) echo 'Yes — merge commit (keeps every commit)' ;;
    opt_merge_squash) echo 'Yes — squash into a single commit' ;;
    opt_merge_skip) echo 'No, keep the branch as it is' ;;
    merge_pr_hint) echo 'Tip: a merge commit marks the pull request as merged on GitHub; a squash leaves it open.' ;;
    kept_unmerged) echo '{1} is pushed and left unmerged.' ;;
    dirty_cannot_merge) echo 'Uncommitted changes are left: skipping the merge to keep them safe.' ;;
    q_squash_message) echo 'Message for the squashed commit' ;;
    target_diverged) echo 'Local {1} has diverged from the remote. Reconcile it first (git pull --rebase).' ;;
    merge_failed) echo 'Merge failed (see the message above).' ;;
    conflict) echo 'Merge conflict between {1} and {2}:' ;;
    q_conflict) echo 'How do you want to handle it?' ;;
    opt_resolve) echo 'Resolve it myself (stop here)' ;;
    opt_abort) echo 'Abort the merge and go back' ;;
    merge_aborted) echo 'Merge aborted. You are back on {1}, nothing was pushed.' ;;
    resolve_steps) echo 'Fix the files above, then: git add <files> && git commit && git push {1} {2}' ;;
    merged) echo 'Merged {1} into {2} and pushed' ;;
    q_tag) echo 'Create a release tag?' ;;
    last_tag) echo 'Last tag: {1}' ;;
    q_tag_version) echo 'Version' ;;
    opt_custom_tag) echo 'Other…' ;;
    q_custom_tag) echo 'Tag name' ;;
    tag_invalid) echo '"{1}" is not a valid tag name.' ;;
    tag_exists) echo 'Tag {1} already exists: no tag created.' ;;
    tagged) echo 'Tagged and pushed {1}' ;;
    q_delete) echo 'Delete {1} locally and on {2}?' ;;
    kept_branch) echo 'Kept {1}.' ;;
    local_delete_failed) echo 'Could not delete local {1} (see above).' ;;
    remote_delete_failed) echo 'Could not delete {1} on the remote (see above).' ;;
    deleted) echo 'Deleted {1}' ;;
    all_done) echo 'All done' ;;
    *) echo "$1" ;;
  esac
}

msg_fr() {
  case $1 in
    tagline) echo 'tout votre workflow Git en une commande guidée' ;;
    usage) echo 'Utilisation' ;;
    options) echo 'Options' ;;
    environment) echo 'Environnement' ;;
    h_message) echo 'message de commit (saute la question)' ;;
    h_dry_run) echo 'affiche chaque commande Git sans l’exécuter' ;;
    h_lang) echo 'langue de l’interface (par défaut : selon LANG)' ;;
    h_no_conv) echo 'ne pas ajouter de préfixe Conventional Commits' ;;
    h_no_logs) echo 'ne pas écrire le fichier de log' ;;
    h_no_color) echo 'désactiver les couleurs (NO_COLOR est aussi respecté)' ;;
    h_version) echo 'afficher la version' ;;
    h_help) echo 'afficher cette aide' ;;
    unknown_option) echo 'Option inconnue : {1}' ;;
    missing_value) echo 'L’option {1} attend une valeur.' ;;
    bad_lang) echo 'Langue non prise en charge : {1} (fr ou en).' ;;
    see_help) echo 'Lancez gitpush --help pour l’aide.' ;;
    need_git) echo 'Git n’est pas installé ou absent du PATH.' ;;
    git_too_old) echo 'Git {1} est trop ancien : gitpush demande Git 2.23 ou plus.' ;;
    not_repo) echo 'Ce dossier n’est pas un dépôt Git. Lancez gitpush depuis un projet.' ;;
    no_commit) echo 'Ce dépôt n’a encore aucun commit. Faites un premier commit puis relancez gitpush.' ;;
    detached) echo 'HEAD est détachée. Placez-vous d’abord sur une branche (git switch <branche>).' ;;
    no_remote) echo 'Aucun remote nommé « {1} ». Ajoutez-en un : git remote add {1} <url>' ;;
    op_in_progress) echo 'Un merge ou un rebase est en cours. Terminez-le ou annulez-le d’abord.' ;;
    repo) echo 'dépôt' ;;
    branch) echo 'branche' ;;
    dry_run_on) echo 'Dry run : les commandes sont affichées, rien n’est modifié.' ;;
    fetch_failed) echo 'Impossible de joindre « {1} ». Vérifiez le réseau et vos accès (git remote -v).' ;;
    q_what_to_do) echo 'Que voulez-vous faire ?' ;;
    opt_continue) echo 'Continuer sur {1}' ;;
    opt_new_from) echo 'Nouvelle branche depuis {1}' ;;
    opt_setup_develop) echo 'Créer une branche develop (Git Flow), puis brancher dessus' ;;
    opt_quit) echo 'Quitter' ;;
    invalid_choice) echo 'Tapez un nombre entre 1 et {1}.' ;;
    invalid_yes_no) echo 'Répondez o ou n.' ;;
    input_closed) echo 'Entrée fermée : abandon.' ;;
    default_hint) echo 'Entrée = {1}' ;;
    aborted) echo 'Interrompu.' ;;
    bye) echo 'Rien n’a été modifié. À bientôt !' ;;
    q_branch_type) echo 'Type de branche' ;;
    type_feature) echo 'nouvelle fonctionnalité' ;;
    type_fix) echo 'correction de bug' ;;
    type_hotfix) echo 'correctif urgent en production' ;;
    type_refactor) echo 'réécriture, même comportement' ;;
    type_perf) echo 'performance' ;;
    type_docs) echo 'documentation' ;;
    type_test) echo 'tests' ;;
    type_chore) echo 'maintenance, dépendances' ;;
    type_release) echo 'préparation de version' ;;
    q_branch_name) echo 'Nom de la branche (texte libre, il sera normalisé)' ;;
    name_empty) echo 'Le nom doit contenir au moins une lettre ou un chiffre.' ;;
    name_invalid) echo '« {1} » n’est pas un nom de branche valide.' ;;
    branch_exists) echo 'La branche {1} existe déjà. Choisissez un autre nom.' ;;
    branch_created) echo '{1} créée depuis {2}' ;;
    switch_failed) echo 'Git a refusé de changer de branche (voir le message ci-dessus). Rien n’est perdu.' ;;
    develop_created) echo '{1} créée et poussée' ;;
    no_changes) echo 'Aucune modification locale.' ;;
    local_changes) echo 'Modifications locales' ;;
    q_changes) echo 'Que voulez-vous en faire ?' ;;
    opt_commit_all) echo 'Tout committer' ;;
    opt_commit_staged) echo 'Committer seulement ce qui est indexé' ;;
    opt_stash) echo 'Les remiser (mises de côté, pas de commit)' ;;
    stashed) echo 'Modifications remisées. Récupérez-les avec : git stash pop' ;;
    q_commit_message) echo 'Message de commit' ;;
    message_empty) echo 'Le message de commit ne peut pas être vide.' ;;
    committed) echo 'Commit {1}' ;;
    commit_failed) echo 'Le commit a échoué (un hook l’a peut-être refusé, voir ci-dessus).' ;;
    up_to_date) echo '{1} est déjà à jour sur le remote.' ;;
    pushed) echo '{1} poussée sur {2}' ;;
    push_failed) echo 'Le push vers « {1} » a échoué (voir le message ci-dessus).' ;;
    q_rebase) echo 'La branche distante a des commits que vous n’avez pas. Rebaser dessus et repousser ?' ;;
    rebase_failed) echo 'Le rebase a échoué. Corrigez puis : git rebase --continue (ou --abort).' ;;
    q_target) echo 'Branche cible de la pull request / du merge' ;;
    target) echo 'Cible : {1}' ;;
    gh_missing) echo 'Installez GitHub CLI (https://cli.github.com) pour ouvrir des pull requests d’ici.' ;;
    pr_exists) echo 'Pull request déjà ouverte : {1}' ;;
    q_open_pr) echo 'Ouvrir une pull request vers {1} ?' ;;
    q_pr_title) echo 'Titre de la pull request' ;;
    q_pr_body) echo 'Description (optionnelle)' ;;
    q_draft) echo 'L’ouvrir en brouillon (draft) ?' ;;
    pr_created) echo 'Pull request ouverte.' ;;
    pr_failed) echo 'Impossible d’ouvrir la pull request (voir ci-dessus). On continue.' ;;
    q_merge) echo 'Fusionner {1} dans {2} maintenant ?' ;;
    opt_merge_commit) echo 'Oui — commit de merge (garde tous les commits)' ;;
    opt_merge_squash) echo 'Oui — squash en un seul commit' ;;
    opt_merge_skip) echo 'Non, garder la branche telle quelle' ;;
    merge_pr_hint) echo 'Astuce : un commit de merge marque la pull request comme fusionnée sur GitHub ; un squash la laisse ouverte.' ;;
    kept_unmerged) echo '{1} est poussée, sans fusion.' ;;
    dirty_cannot_merge) echo 'Il reste des modifications non commitées : merge ignoré pour ne rien perdre.' ;;
    q_squash_message) echo 'Message du commit squashé' ;;
    target_diverged) echo '{1} local a divergé du remote. Réconciliez-le d’abord (git pull --rebase).' ;;
    merge_failed) echo 'Le merge a échoué (voir le message ci-dessus).' ;;
    conflict) echo 'Conflit de merge entre {1} et {2} :' ;;
    q_conflict) echo 'Comment voulez-vous le gérer ?' ;;
    opt_resolve) echo 'Le résoudre moi-même (arrêter ici)' ;;
    opt_abort) echo 'Annuler le merge et revenir en arrière' ;;
    merge_aborted) echo 'Merge annulé. Vous êtes revenu sur {1}, rien n’a été poussé.' ;;
    resolve_steps) echo 'Corrigez les fichiers ci-dessus, puis : git add <fichiers> && git commit && git push {1} {2}' ;;
    merged) echo '{1} fusionnée dans {2} et poussée' ;;
    q_tag) echo 'Créer un tag de version ?' ;;
    last_tag) echo 'Dernier tag : {1}' ;;
    q_tag_version) echo 'Version' ;;
    opt_custom_tag) echo 'Autre…' ;;
    q_custom_tag) echo 'Nom du tag' ;;
    tag_invalid) echo '« {1} » n’est pas un nom de tag valide.' ;;
    tag_exists) echo 'Le tag {1} existe déjà : aucun tag créé.' ;;
    tagged) echo 'Tag {1} créé et poussé' ;;
    q_delete) echo 'Supprimer {1} en local et sur {2} ?' ;;
    kept_branch) echo '{1} conservée.' ;;
    local_delete_failed) echo 'Impossible de supprimer {1} en local (voir ci-dessus).' ;;
    remote_delete_failed) echo 'Impossible de supprimer {1} sur le remote (voir ci-dessus).' ;;
    deleted) echo '{1} supprimée' ;;
    all_done) echo 'Terminé' ;;
    *) msg_en "$1" ;;
  esac
}

# ---------- output ----------

setup_colors() {
  if [[ $USE_COLOR == 1 && -t 1 && -z ${NO_COLOR:-} && ${TERM:-dumb} != dumb ]]; then
    C_RESET=$'\033[0m' C_BOLD=$'\033[1m' C_DIM=$'\033[2m'
    C_RED=$'\033[31m' C_GREEN=$'\033[32m' C_YELLOW=$'\033[33m'
    C_BLUE=$'\033[34m' C_MAGENTA=$'\033[35m' C_CYAN=$'\033[36m'
  fi
}

paint() { printf '%s%s%s' "$1" "$2" "$C_RESET"; }
bold() { paint "$C_BOLD" "$1"; }
dim() { paint "$C_DIM" "$1"; }
hl() { paint "$C_CYAN" "$1"; }

step() { printf '\n%s %s\n' "$(paint "$C_MAGENTA" '◆')" "$(bold "$1")"; }
ok() {
  # In dry-run nothing happened: never claim success with a check mark.
  if [[ $DRY_RUN == 1 ]]; then
    printf '%s %s %s\n' "$(paint "$C_YELLOW" '○')" "$1" "$(dim '(dry-run)')"
  else
    printf '%s %s\n' "$(paint "$C_GREEN" '✔')" "$1"
  fi
}
info() { printf '%s %s\n' "$(paint "$C_BLUE" '•')" "$1"; }
warn() { printf '%s %s\n' "$(paint "$C_YELLOW" '▲')" "$1"; }
err() { printf '%s %s\n' "$(paint "$C_RED" '✖')" "$1" >&2; }

log() {
  if [[ $LOGS != 1 ]]; then return 0; fi
  # Logging is best effort: an unwritable log must never break the workflow.
  if ! mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null ||
    ! printf '[%s] [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" "$2" 2>/dev/null >>"$LOG_FILE"; then
    LOGS=0
  fi
}

die() {
  err "$1"
  log ERROR "$1"
  exit "${2:-1}"
}

# Shell-quoted rendering of a command, for display and logs.
quote_cmd() {
  local out="" arg
  for arg in "$@"; do
    if [[ $arg =~ ^[A-Za-z0-9_./:@=+,-]+$ ]]; then
      out+=" $arg"
    elif [[ $arg != *\'* ]]; then
      out+=" '$arg'"
    else
      out+=" $(printf '%q' "$arg")"
    fi
  done
  printf '%s' "${out# }"
}

# Every state-changing command goes through run: it is shown, logged, and
# skipped in dry-run. Arguments are passed as-is, never re-parsed by a shell.
run() {
  local shown
  shown=$(quote_cmd "$@")
  log RUN "$shown"
  if [[ $DRY_RUN == 1 ]]; then
    printf '  %s %s\n' "$(paint "$C_YELLOW" 'dry-run')" "$(dim "$shown")"
    return 0
  fi
  printf '  %s\n' "$(dim "\$ $shown")"
  "$@"
}

# ---------- prompts ----------

# Locals are prefixed: bash scoping is dynamic, so a plain "answer" would
# shadow the caller's variable that printf -v must set.
read_answer() { # $1 = variable to set
  local __read_answer
  printf '%s ' "$(paint "$C_CYAN" '›')"
  if ! IFS= read -r -e __read_answer; then
    printf '\n'
    die "$(t input_closed)"
  fi
  printf -v "$1" '%s' "$__read_answer"
}

ask() { # $1 = variable, $2 = question, $3 = default
  local question=$2 default=${3:-} answer
  step "$question"
  if [[ -n $default ]]; then printf '  %s\n' "$(dim "$(t default_hint "$default")")"; fi
  read_answer answer
  if [[ -z $answer ]]; then answer=$default; fi
  printf -v "$1" '%s' "$answer"
}

confirm() { # $1 = question, $2 = default (y|n); succeeds on yes
  local default=${2:-n} hint answer
  if [[ $default == y ]]; then hint='[Y/n]'; else hint='[y/N]'; fi
  [[ $UI_LANG == fr ]] && hint=$(printf '%s' "$hint" | tr 'Yy' 'Oo')
  while :; do
    printf '\n%s %s %s ' "$(paint "$C_MAGENTA" '◆')" "$(bold "$1")" "$(dim "$hint")"
    if ! IFS= read -r -e answer; then
      printf '\n'
      die "$(t input_closed)"
    fi
    answer=$(printf '%s' "${answer:-$default}" | tr '[:upper:]' '[:lower:]')
    case $answer in
      y | yes | o | oui) return 0 ;;
      n | no | non) return 1 ;;
      *) warn "$(t invalid_yes_no)" ;;
    esac
  done
}

MENU_KEYS=()
MENU_LABELS=()
menu_reset() {
  MENU_KEYS=()
  MENU_LABELS=()
}
menu_add() {
  MENU_KEYS+=("$1")
  MENU_LABELS+=("$2")
}
menu_pick() { # $1 = variable set to the chosen key, $2 = question
  local n=${#MENU_KEYS[@]} i answer
  step "$2"
  for ((i = 0; i < n; i++)); do
    printf '  %s  %s\n' "$(paint "$C_CYAN" "$((i + 1))")" "${MENU_LABELS[$i]}"
  done
  while :; do
    read_answer answer
    if [[ $answer =~ ^[1-9][0-9]*$ ]] && ((answer <= n)); then
      printf -v "$1" '%s' "${MENU_KEYS[$((answer - 1))]}"
      return 0
    fi
    warn "$(t invalid_choice "$n")"
  done
}

# ---------- pure helpers ----------

# "User Auth!" → "user-auth"
slugify() {
  local s
  s=$(printf '%s' "$1" | iconv -f UTF-8 -t ASCII//TRANSLIT 2>/dev/null) || s=$1
  s=$(printf '%s' "$s" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9.]+/-/g; s/^[-.]+//; s/[-.]+$//')
  s=${s:0:60}
  printf '%s' "${s%-}"
}

# next_version <last tag or ""> <patch|minor|major> — keeps the "v" style.
next_version() {
  local re='^(v?)([0-9]+)\.([0-9]+)\.([0-9]+)' prefix=v major=0 minor=0 patch=0
  if [[ $1 =~ $re ]]; then
    prefix=${BASH_REMATCH[1]}
    major=$((10#${BASH_REMATCH[2]})) minor=$((10#${BASH_REMATCH[3]})) patch=$((10#${BASH_REMATCH[4]}))
  fi
  case $2 in
    major) major=$((major + 1)) minor=0 patch=0 ;;
    minor) minor=$((minor + 1)) patch=0 ;;
    *) patch=$((patch + 1)) ;;
  esac
  printf '%s%d.%d.%d' "$prefix" "$major" "$minor" "$patch"
}

# conventional_message <branch kind> <message> — adds a Conventional Commits
# type unless the message already has one or the kind is unknown.
conventional_message() {
  local kind=$1 msg=$2 prefix="" re='^[a-z]+(\([^)]*\))?!?: '
  if [[ $CONVENTIONAL != 1 || $msg =~ $re ]]; then
    printf '%s' "$msg"
    return 0
  fi
  case $kind in
    feature | feat) prefix=feat ;;
    fix | bugfix | hotfix) prefix=fix ;;
    refactor | perf | docs | test | chore | ci | build | style) prefix=$kind ;;
    release | update) prefix=chore ;;
  esac
  if [[ -n $prefix ]]; then printf '%s: %s' "$prefix" "$msg"; else printf '%s' "$msg"; fi
}

type_icon() {
  case $1 in
    feature) printf '✨' ;; fix) printf '🐛' ;; hotfix) printf '🚑' ;;
    refactor) printf '🔄' ;; perf) printf '📈' ;; docs) printf '📝' ;;
    test) printf '✅' ;; chore) printf '🧰' ;; release) printf '🚀' ;;
  esac
}

# ---------- git helpers ----------

local_exists() { git show-ref --verify --quiet "refs/heads/$1"; }
remote_exists() { git show-ref --verify --quiet "refs/remotes/$REMOTE/$1"; }
has_develop() { local_exists develop || remote_exists develop; }
has_staged() { ! git diff --cached --quiet; }
has_unstaged() { ! git diff --quiet; }
has_untracked() { [[ -n $(git ls-files --others --exclude-standard --directory --no-empty-directory) ]]; }
is_dirty() { has_staged || has_unstaged || has_untracked; }
branch_kind() { if [[ $1 == */* ]]; then printf '%s' "${1%%/*}"; fi; }

detect_default_branch() {
  local head b
  if [[ -n ${GITPUSH_MAIN:-} ]]; then
    printf '%s' "$GITPUSH_MAIN"
    return 0
  fi
  if head=$(git symbolic-ref --short -q "refs/remotes/$REMOTE/HEAD"); then
    printf '%s' "${head#"$REMOTE"/}"
    return 0
  fi
  for b in main master; do
    if local_exists "$b" || remote_exists "$b"; then
      printf '%s' "$b"
      return 0
    fi
  done
  printf 'main'
}

# Where a new branch should start: the remote copy of the base (freshly
# fetched), unless the local one holds commits not pushed yet.
base_ref() {
  local b=$1
  if ! remote_exists "$b"; then
    printf '%s' "$b"
  elif local_exists "$b" && ! git merge-base --is-ancestor "$b" "$REMOTE/$b"; then
    printf '%s' "$b"
  else
    printf '%s' "$REMOTE/$b"
  fi
}

# ---------- workflow steps ----------

preflight() {
  local version major minor
  command -v git >/dev/null 2>&1 || die "$(t need_git)"
  version=$(git version | sed -E 's/^git version ([0-9]+)\.([0-9]+).*/\1 \2/')
  read -r major minor <<<"$version"
  if ((major < 2 || (major == 2 && minor < 23))); then die "$(t git_too_old "$major.$minor")"; fi
  git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "$(t not_repo)"
  git rev-parse --verify -q HEAD >/dev/null || die "$(t no_commit)"
  CURRENT=$(git symbolic-ref --short -q HEAD) || die "$(t detached)"
  git remote get-url "$REMOTE" >/dev/null 2>&1 || die "$(t no_remote "$REMOTE")"
  if [[ -e $(git rev-parse --git-path MERGE_HEAD) || -d $(git rev-parse --git-path rebase-merge) ||
    -d $(git rev-parse --git-path rebase-apply) ]]; then
    die "$(t op_in_progress)"
  fi
}

print_header() {
  local repo
  repo=$(basename "$(git rev-parse --show-toplevel)")
  printf '\n%s %s  %s  %s %s  %s  %s %s\n' \
    "$(paint "$C_BOLD$C_MAGENTA" '▲ gitpush')" "$(dim "v$VERSION")" "$(dim '·')" \
    "$(dim "$(t repo)")" "$(bold "$repo")" "$(dim '·')" "$(dim "$(t branch)")" "$(hl "$CURRENT")"
  if [[ $DRY_RUN == 1 ]]; then warn "$(t dry_run_on)"; fi
}

# Fetching only updates remote-tracking refs, so it also runs in dry-run:
# every later decision (bases, ahead/behind) is made on fresh data.
sync_remote() {
  printf '\n  %s\n' "$(dim "\$ git fetch --prune $REMOTE")"
  git fetch -q --prune "$REMOTE" || die "$(t fetch_failed "$REMOTE")"
  DEFAULT_BRANCH=$(detect_default_branch)
}

choose_work_branch() {
  local choice
  menu_reset
  if [[ $CURRENT != "$DEFAULT_BRANCH" ]]; then menu_add continue "$(t opt_continue "$(hl "$CURRENT")")"; fi
  menu_add new_default "$(t opt_new_from "$(hl "$DEFAULT_BRANCH")")"
  if has_develop && [[ $CURRENT != develop ]]; then
    menu_add new_develop "$(t opt_new_from "$(hl develop)")"
  elif ! has_develop && [[ $CURRENT == "$DEFAULT_BRANCH" ]]; then
    menu_add setup_develop "$(t opt_setup_develop)"
  fi
  menu_add quit "$(t opt_quit)"
  menu_pick choice "$(t q_what_to_do)"
  case $choice in
    continue) WORK_BRANCH=$CURRENT ;;
    new_default) create_work_branch "$DEFAULT_BRANCH" ;;
    new_develop) create_work_branch develop ;;
    setup_develop)
      setup_develop
      create_work_branch develop
      ;;
    *)
      info "$(t bye)"
      exit 0
      ;;
  esac
}

setup_develop() {
  run git branch develop "$(base_ref "$DEFAULT_BRANCH")" || die "$(t switch_failed)"
  run git push -q -u "$REMOTE" develop || die "$(t push_failed "$REMOTE")"
  ok "$(t develop_created "$(hl develop)")"
}

pick_branch_type() { # $1 = variable
  local ty picked
  menu_reset
  for ty in $BRANCH_TYPES; do
    menu_add "$ty" "$(type_icon "$ty") $(bold "$(printf '%-9s' "$ty")") $(dim "$(t "type_$ty")")"
  done
  menu_pick picked "$(t q_branch_type)"
  printf -v "$1" '%s' "$picked"
}

create_work_branch() { # $1 = base branch
  local kind name slug
  BASE_BRANCH=$1
  pick_branch_type kind
  while :; do
    ask name "$(t q_branch_name)"
    slug=$(slugify "$name")
    if [[ -z $slug ]]; then
      warn "$(t name_empty)"
    elif ! git check-ref-format --branch "$kind/$slug" >/dev/null 2>&1; then
      warn "$(t name_invalid "$kind/$slug")"
    elif local_exists "$kind/$slug" || remote_exists "$kind/$slug"; then
      warn "$(t branch_exists "$(hl "$kind/$slug")")"
    else
      break
    fi
  done
  WORK_BRANCH="$kind/$slug"
  run git switch -q --no-track -c "$WORK_BRANCH" "$(base_ref "$BASE_BRANCH")" || die "$(t switch_failed)"
  ok "$(t branch_created "$(hl "$WORK_BRANCH")" "$(hl "$BASE_BRANCH")")"
}

show_status() {
  local lines line shown=0 total color=never
  if [[ -n $C_RESET ]]; then color=always; fi
  lines=$(git -c color.status="$color" status --short)
  total=$(printf '%s\n' "$lines" | wc -l | tr -d ' ')
  while IFS= read -r line; do
    shown=$((shown + 1))
    if ((shown > 10)); then break; fi
    printf '    %s\n' "$line"
  done <<<"$lines"
  if ((total > 10)); then printf '    %s\n' "$(dim "… +$((total - 10))")"; fi
}

handle_changes() {
  local choice
  if ! is_dirty; then
    info "$(t no_changes)"
    return 0
  fi
  menu_reset
  menu_add all "$(t opt_commit_all)"
  if has_staged && { has_unstaged || has_untracked; }; then menu_add staged "$(t opt_commit_staged)"; fi
  menu_add stash "$(t opt_stash)"
  menu_add quit "$(t opt_quit)"
  step "$(t local_changes)"
  show_status
  menu_pick choice "$(t q_changes)"
  case $choice in
    all)
      run git add -A || die "$(t commit_failed)"
      commit_changes
      ;;
    staged) commit_changes ;;
    stash)
      run git stash push -q -u -m "gitpush: $WORK_BRANCH" || die "$(t commit_failed)"
      warn "$(t stashed)"
      ;;
    *)
      info "$(t bye)"
      exit 0
      ;;
  esac
}

commit_changes() {
  local msg=$MESSAGE_ARG
  while [[ -z $msg ]]; do
    ask msg "$(t q_commit_message)"
    if [[ -z $msg ]]; then warn "$(t message_empty)"; fi
  done
  msg=$(conventional_message "$(branch_kind "$WORK_BRANCH")" "$msg")
  run git commit -q -m "$msg" || die "$(t commit_failed)"
  ok "$(t committed "$(bold "$msg")")"
}

push_branch() {
  if remote_exists "$WORK_BRANCH" && [[ $(git rev-parse HEAD) == "$(git rev-parse "$REMOTE/$WORK_BRANCH")" ]]; then
    info "$(t up_to_date "$(hl "$WORK_BRANCH")")"
    return 0
  fi
  if run git push -q -u "$REMOTE" "$WORK_BRANCH"; then
    ok "$(t pushed "$(hl "$WORK_BRANCH")" "$REMOTE")"
    return 0
  fi
  # Rejected: most often the remote branch moved on. Offer to catch up.
  git fetch -q "$REMOTE" || die "$(t push_failed "$REMOTE")"
  if remote_exists "$WORK_BRANCH" && ! git merge-base --is-ancestor "$REMOTE/$WORK_BRANCH" HEAD &&
    confirm "$(t q_rebase)" y; then
    run git pull -q --rebase "$REMOTE" "$WORK_BRANCH" || die "$(t rebase_failed)"
    run git push -q -u "$REMOTE" "$WORK_BRANCH" || die "$(t push_failed "$REMOTE")"
    ok "$(t pushed "$(hl "$WORK_BRANCH")" "$REMOTE")"
    return 0
  fi
  die "$(t push_failed "$REMOTE")"
}

resolve_target() {
  local choice
  if [[ -n $BASE_BRANCH ]]; then
    TARGET_BRANCH=$BASE_BRANCH
  elif [[ $WORK_BRANCH == develop ]] || ! has_develop; then
    TARGET_BRANCH=$DEFAULT_BRANCH
  else
    menu_reset
    menu_add develop "$(hl develop)"
    menu_add "$DEFAULT_BRANCH" "$(hl "$DEFAULT_BRANCH")"
    menu_pick choice "$(t q_target)"
    TARGET_BRANCH=$choice
    return 0
  fi
  info "$(t target "$(hl "$TARGET_BRANCH")")"
}

offer_pr() {
  local url title body
  local -a cmd
  [[ $(git remote get-url "$REMOTE") == *github.com* ]] || return 0
  if ! command -v gh >/dev/null 2>&1; then
    info "$(t gh_missing)"
    return 0
  fi
  # No PR for this branch (or gh cannot tell): offer to open one.
  if url=$(gh pr view "$WORK_BRANCH" --json url --jq .url 2>/dev/null) && [[ -n $url ]]; then
    PR_URL=$url
    info "$(t pr_exists "$(hl "$url")")"
    return 0
  fi
  confirm "$(t q_open_pr "$(hl "$TARGET_BRANCH")")" y || return 0
  ask title "$(t q_pr_title)" "$(git log -1 --format=%s)"
  ask body "$(t q_pr_body)"
  cmd=(gh pr create --base "$TARGET_BRANCH" --head "$WORK_BRANCH" --title "$title" --body "$body")
  if confirm "$(t q_draft)" n; then cmd+=(--draft); fi
  if run "${cmd[@]}"; then
    PR_URL=created
    ok "$(t pr_created)"
  else
    warn "$(t pr_failed)"
  fi
}

offer_merge() {
  local choice
  menu_reset
  menu_add merge "$(t opt_merge_commit)"
  menu_add squash "$(t opt_merge_squash)"
  menu_add skip "$(t opt_merge_skip)"
  if [[ -n $PR_URL ]]; then info "$(t merge_pr_hint)"; fi
  menu_pick choice "$(t q_merge "$(hl "$WORK_BRANCH")" "$(hl "$TARGET_BRANCH")")"
  if [[ $choice == skip ]]; then
    info "$(t kept_unmerged "$(hl "$WORK_BRANCH")")"
    return 0
  fi
  if has_staged || has_unstaged; then
    warn "$(t dirty_cannot_merge)"
    return 0
  fi
  merge_into_target "$choice"
}

merge_into_target() { # $1 = merge|squash
  local msg=""
  if [[ $1 == squash ]]; then ask msg "$(t q_squash_message)" "$(git log -1 --format=%s)"; fi
  run git switch -q "$TARGET_BRANCH" || die "$(t switch_failed)"
  if remote_exists "$TARGET_BRANCH"; then
    run git merge -q --ff-only "$REMOTE/$TARGET_BRANCH" || die "$(t target_diverged "$(hl "$TARGET_BRANCH")")"
  fi
  if [[ $1 == squash ]]; then
    if ! { run git merge -q --squash "$WORK_BRANCH" && run git commit -q -m "$msg"; }; then
      handle_conflict squash
    fi
  else
    run git merge -q --no-ff --no-edit "$WORK_BRANCH" || handle_conflict merge
  fi
  run git push -q "$REMOTE" "$TARGET_BRANCH" || die "$(t push_failed "$REMOTE")"
  MERGE_MODE=$1
  ok "$(t merged "$(hl "$WORK_BRANCH")" "$(hl "$TARGET_BRANCH")")"
}

handle_conflict() { # $1 = merge|squash
  local choice
  if [[ -z $(git ls-files -u) ]]; then die "$(t merge_failed)"; fi
  err "$(t conflict "$(hl "$WORK_BRANCH")" "$(hl "$TARGET_BRANCH")")"
  git diff --name-only --diff-filter=U | sed 's/^/    /' >&2
  menu_reset
  menu_add resolve "$(t opt_resolve)"
  menu_add abort "$(t opt_abort)"
  menu_pick choice "$(t q_conflict)"
  if [[ $choice == resolve ]]; then
    info "$(t resolve_steps "$REMOTE" "$TARGET_BRANCH")"
    exit 1
  fi
  if [[ $1 == squash ]]; then run git reset -q --merge; else run git merge --abort; fi
  run git switch -q "$WORK_BRANCH"
  die "$(t merge_aborted "$(hl "$WORK_BRANCH")")"
}

offer_tag() {
  local last choice tag part
  [[ $TARGET_BRANCH == "$DEFAULT_BRANCH" ]] || return 0
  confirm "$(t q_tag)" n || return 0
  last=$(git describe --tags --abbrev=0 2>/dev/null) || last=""
  if [[ -n $last ]]; then info "$(t last_tag "$(hl "$last")")"; fi
  menu_reset
  for part in patch minor major; do
    tag=$(next_version "$last" "$part")
    menu_add "$tag" "$(bold "$tag")  $(dim "$part")"
  done
  menu_add custom "$(t opt_custom_tag)"
  menu_pick choice "$(t q_tag_version)"
  tag=$choice
  while [[ $tag == custom ]] || ! git check-ref-format "refs/tags/$tag"; do
    if [[ $tag != custom ]]; then warn "$(t tag_invalid "$tag")"; fi
    ask tag "$(t q_custom_tag)"
  done
  if git show-ref --verify --quiet "refs/tags/$tag"; then
    warn "$(t tag_exists "$(hl "$tag")")"
    return 0
  fi
  run git tag -a "$tag" -m "Release $tag" || die "$(t tag_invalid "$tag")"
  run git push -q "$REMOTE" "$tag" || die "$(t push_failed "$REMOTE")"
  ok "$(t tagged "$(hl "$tag")")"
}

offer_cleanup() {
  local flag=-d
  if [[ $WORK_BRANCH == "$DEFAULT_BRANCH" || $WORK_BRANCH == develop ]]; then return 0; fi
  if ! confirm "$(t q_delete "$(hl "$WORK_BRANCH")" "$REMOTE")" y; then
    info "$(t kept_branch "$(hl "$WORK_BRANCH")")"
    return 0
  fi
  # A squash merge rewrites the commits, so Git cannot see the branch as
  # merged; its content is in the squash commit we just pushed.
  if [[ $MERGE_MODE == squash ]]; then flag=-D; fi
  run git branch -q "$flag" "$WORK_BRANCH" || warn "$(t local_delete_failed "$(hl "$WORK_BRANCH")")"
  if remote_exists "$WORK_BRANCH"; then
    run git push -q "$REMOTE" --delete "$WORK_BRANCH" || warn "$(t remote_delete_failed "$(hl "$WORK_BRANCH")")"
  fi
  ok "$(t deleted "$(hl "$WORK_BRANCH")")"
}

# ---------- CLI ----------

show_help() {
  cat <<EOF
$(bold "gitpush $VERSION") — $(t tagline)

$(bold "$(t usage)"): gitpush [options]

$(bold "$(t options)"):
  -m, --message <msg>   $(t h_message)
  -n, --dry-run         $(t h_dry_run)
      --lang <fr|en>    $(t h_lang)
      --no-conventional $(t h_no_conv)
      --no-logs         $(t h_no_logs)
      --no-color        $(t h_no_color)
  -V, --version         $(t h_version)
  -h, --help            $(t h_help)

$(bold "$(t environment)"):
  GITPUSH_LANG=fr|en   GITPUSH_REMOTE=origin   GITPUSH_MAIN=<branch>
  GITPUSH_CONVENTIONAL=0   GITPUSH_NO_LOGS=1   GITPUSH_LOG_FILE=<path>   NO_COLOR=1
EOF
}

parse_args() {
  while (($#)); do
    case $1 in
      -n | --dry-run) DRY_RUN=1 ;;
      -m | --message)
        if (($# < 2)); then die "$(t missing_value "$1")" 2; fi
        MESSAGE_ARG=$2
        shift
        ;;
      --message=*) MESSAGE_ARG=${1#*=} ;;
      --lang)
        if (($# < 2)); then die "$(t missing_value "$1")" 2; fi
        case $2 in fr | en) UI_LANG=$2 ;; *) die "$(t bad_lang "$2")" 2 ;; esac
        shift
        ;;
      --no-conventional) CONVENTIONAL=0 ;;
      --no-logs) LOGS=0 ;;
      --no-color) USE_COLOR=0 ;;
      -V | --version)
        printf 'gitpush %s\n' "$VERSION"
        exit 0
        ;;
      -h | --help) SHOW_HELP=1 ;;
      *)
        err "$(t unknown_option "$1")"
        err "$(t see_help)"
        exit 2
        ;;
    esac
    shift
  done
}

on_interrupt() {
  printf '\n'
  warn "$(t aborted)"
  exit 130
}

main() {
  UI_LANG=$(detect_lang)
  parse_args "$@"
  setup_colors
  if [[ $SHOW_HELP == 1 ]]; then
    show_help
    exit 0
  fi
  trap on_interrupt INT
  preflight
  print_header
  sync_remote
  log INFO "start in $(git rev-parse --show-toplevel) on $CURRENT"
  choose_work_branch
  handle_changes
  push_branch
  resolve_target
  offer_pr
  offer_merge
  if [[ -n $MERGE_MODE ]]; then
    offer_tag
    offer_cleanup
  fi
  printf '\n%s %s\n\n' "$(paint "$C_GREEN$C_BOLD" '✔')" "$(bold "$(t all_done)")"
  log INFO "done: $WORK_BRANCH → ${TARGET_BRANCH:-}"
}

# Sourcing (for tests) defines the functions without running the workflow.
# BASH_SOURCE is empty when the script is piped in (curl … | bash): run then.
if [[ ${BASH_SOURCE[0]:-$0} == "$0" ]]; then
  main "$@"
fi
