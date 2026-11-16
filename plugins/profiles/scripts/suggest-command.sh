#!/usr/bin/env bash
# Print "<slash command><TAB><reason>" for this workspace's profile state, or nothing.
# The hooks module (hooks/register.ts) toasts the reason and suggests the command.
# Usage: suggest-command.sh [workspace-dir]
set -uo pipefail

here="$(dirname "$0")"
# shellcheck source=_lib.sh
. "$here/_lib.sh"
pcfg_git_noninteractive

workspace="${1:-${CLAUDE_PROJECT_DIR:-$PWD}}"
marker="$(marker_read_path "$workspace")"

# Same exclusions as the SessionStart hook: global ~/.claude, and an
# unclassified checkout of this plugin's own source repo.
[ "$workspace" = "$HOME/.claude" ] && exit 0
if [ -z "$marker" ] && \
   grep -q '"name"[[:space:]]*:[[:space:]]*"profiles"' "$workspace/.claude-plugin/marketplace.json" 2>/dev/null; then
  exit 0
fi

out() { printf '%s\t%s\n' "$1" "$2"; exit 0; }

profile=$(read_marker_profile "$workspace")
if [ -z "$profile" ]; then
  [ -n "$(pcfg_sources)" ] || out "/profiles:init" "No Claude profiles repo configured."
  if [ -d "$workspace/.claude" ]; then
    out "/profiles:set" "This workspace has a .claude folder but no profile marker."
  fi
  out "/profiles:set" "No Claude profile in this workspace."
fi
[ "$profile" = none ] && exit 0

status_kv=$(PROFILES_FETCH=daily bash "$here/profile-status.sh" "$workspace" 2>/dev/null || true)
# Missing, not-git and drift are reported by the SessionStart hook instead.
[ "$(kv_get "$status_kv" state)" = ok ] || exit 0
[ "$(kv_get "$status_kv" drift)" = 1 ] && exit 0
case "$(kv_get "$status_kv" action)" in
  commit) out "/profiles:update" "Profile '$profile' has uncommitted changes." ;;
  push)   out "/profiles:update" "Profile '$profile' has unpushed commits." ;;
  pull|rebase)
    out "/profiles:update" "Profile '$profile' is $(kv_get "$status_kv" behind) commit(s) behind its remote." ;;
esac
exit 0
