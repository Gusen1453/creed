#!/usr/bin/env bash
# Install the commit-message gate for the CURRENT repository.
#
# Writes .git/hooks/commit-msg, or pins core.hooksPath when the repo already
# has hooks of its own (a bare .git/hooks write would be silently ignored in a
# repo that sets core.hooksPath, which is the common case in managed repos).
#
# Usage:
#   install-hook.sh            # install
#   install-hook.sh --check    # report state without writing
#   install-hook.sh --remove   # uninstall
#
# Never overwrites a hook it did not write: an existing foreign commit-msg is
# left alone and reported instead.
set -uo pipefail

MARKER="# installed by creed commit-and-push"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECKER="$SCRIPT_DIR/check-convention.sh"
MODE="${1:-install}"

[ -f "$CHECKER" ] || { printf 'missing checker: %s\n' "$CHECKER" >&2; exit 2; }

# Where git will actually look. In a worktree this resolves to the common dir.
HOOKS_DIR="$(git rev-parse --path-format=absolute --git-path hooks 2>/dev/null)" || {
  printf 'not a git repository\n' >&2; exit 2
}
CONFIGURED_HOOKSPATH="$(git config --get core.hooksPath 2>/dev/null || true)"

hook_body() {
  cat <<EOF
#!/usr/bin/env bash
$MARKER
# Blocks a commit whose subject violates this repo's own convention.
# Bypass deliberately, not reflexively:  git commit --no-verify
checker="$CHECKER"
if [ ! -f "\$checker" ]; then
  # The skill was uninstalled or the checkout moved. Say so and allow the
  # commit rather than bricking every branch in this repository.
  echo "creed commit-msg hook: checker not found at \$checker — skipping" >&2
  exit 0
fi
exec bash "\$checker" commit-msg "\$1"
EOF
}

report() {
  local target="$1" state
  if [ ! -f "$target" ]; then
    state="absent"
  elif grep -qF "$MARKER" "$target" 2>/dev/null; then
    state="installed by creed"
    grep -qF "$CHECKER" "$target" || state="installed, but points at a different checker"
  else
    state="PRESENT AND NOT OURS — will not overwrite"
  fi
  printf '  hooks dir:      %s\n' "$HOOKS_DIR"
  [ -n "$CONFIGURED_HOOKSPATH" ] && printf '  core.hooksPath: %s\n' "$CONFIGURED_HOOKSPATH"
  printf '  commit-msg:     %s\n' "$state"
  [ "$state" = "absent" ] && return 1
  [ "$state" = "installed by creed" ]
}

case "$MODE" in
  --check)
    report "$HOOKS_DIR/commit-msg"
    exit $?
    ;;
  --remove)
    target="$HOOKS_DIR/commit-msg"
    if [ -f "$target" ] && grep -qF "$MARKER" "$target"; then
      rm -f "$target" && printf 'removed %s\n' "$target"
    else
      printf 'nothing to remove at %s\n' "$target"
    fi
    exit 0
    ;;
esac

target="$HOOKS_DIR/commit-msg"

if [ -n "$CONFIGURED_HOOKSPATH" ]; then
  printf 'note: this repo sets core.hooksPath=%s — the effective hooks dir above is what gets used\n' "$CONFIGURED_HOOKSPATH"
fi

if [ -f "$target" ] && ! grep -qF "$MARKER" "$target"; then
  printf 'refusing to overwrite an existing commit-msg hook:\n  %s\n' "$target" >&2
  printf 'Merge this line into it manually instead:\n' >&2
  printf '  exec bash "%s" commit-msg "$1"\n' "$CHECKER" >&2
  exit 2
fi

mkdir -p "$HOOKS_DIR" || { printf 'cannot create %s\n' "$HOOKS_DIR" >&2; exit 2; }
hook_body > "$target"
chmod +x "$target"
printf 'installed %s\n' "$target"
printf '\nwhat this repo'"'"'s convention resolves to:\n'
bash "$CHECKER" convention
