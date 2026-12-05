#!/usr/bin/env bash
# Kept so existing aliases keep working: git-push.sh now ships French and
# English. This forces English; prefer `git-push.sh --lang en` or GITPUSH_LANG=en.
exec "$(dirname "${BASH_SOURCE[0]}")/git-push.sh" --lang en "$@"
