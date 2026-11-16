#!/usr/bin/env bash
# Regressions: backslash values, repeat promote, no-upstream status, drift,
# capture allowlist, suggest-command.
set -uo pipefail
. "$(dirname "$0")/_helpers.sh"
test_setup; trap test_teardown EXIT

repo=$(make_fake_profiles_repo)
write_config "$repo"

# Backslashes survive a config round trip (awk -v would eat them).
pcfg_set_description rust 'uses C:\new\tools'
assert_eq "$(pcfg_description rust)" 'uses C:\new\tools' "description keeps backslashes" || exit 1
pcfg_set_pref promoteMode 'a\tb'
assert_eq "$(pcfg_get_pref promoteMode)" 'a\tb' "pref keeps backslashes" || exit 1

# Promoting twice refuses instead of nesting the copy.
mkdir -p "$HOME/.claude/skills/foo" "$WORKSPACE/.claude"
echo s > "$HOME/.claude/skills/foo/SKILL.md"
run_script promote-component.sh skill foo copy "$WORKSPACE" >/dev/null || exit 1
if run_script promote-component.sh skill foo copy "$WORKSPACE" >/dev/null 2>&1; then
  echo "second promote should fail" >&2; exit 1
fi
[ -e "$WORKSPACE/.claude/skills/foo/foo" ] && { echo "nested copy created" >&2; exit 1; }
rm -rf "$WORKSPACE/.claude"

# No profile marker yet, sources configured -> suggest set.
assert_eq "$(run_script suggest-command.sh "$WORKSPACE" | cut -f1)" "/profiles:set" "suggest set" || exit 1

# A never-pushed branch is not "clean".
git init -q -b lonely "$WORKSPACE/.claude"
git -C "$WORKSPACE/.claude" commit -q --allow-empty -m init
out=$(run_script profile-status.sh "$WORKSPACE")
assert_kv "$out" upstream 0 "no upstream flagged" || exit 1
assert_kv "$out" action push "no upstream needs push" || exit 1

# Marker naming another branch is reported as drift, with no suggestion.
write_marker_json "$WORKSPACE" other
out=$(run_script profile-status.sh "$WORKSPACE")
assert_kv "$out" drift 1 "drift flagged" || exit 1
assert_eq "$(run_script suggest-command.sh "$WORKSPACE")" "" "no suggestion on drift" || exit 1

# Marker matches, branch unpushed -> suggest update.
write_marker_json "$WORKSPACE" lonely
assert_eq "$(run_script suggest-command.sh "$WORKSPACE" | cut -f1)" "/profiles:update" "suggest update" || exit 1

# Capture never stages credentials or runtime state.
mkdir -p "$HOME/.claude/sessions"
echo secret > "$HOME/.claude/.credentials.json"
echo run > "$HOME/.claude/sessions/s.json"
echo cfg > "$HOME/.claude/CLAUDE.md"
run_script capture-user-branch.sh user >/dev/null 2>&1
tracked=$(git -C "$HOME/.claude" ls-files)
assert_contains "$tracked" "CLAUDE.md" "config captured" || exit 1
assert_contains "$tracked" "skills/foo/SKILL.md" "skills captured" || exit 1
case "$tracked" in
  *credentials*|*sessions*) echo "captured runtime/secret files: $tracked" >&2; exit 1 ;;
esac

# Rename back-compat: an old-name marker is read, then replaced on write.
ws="$TEST_TMP/oldws"; mkdir -p "$ws"
printf '{ "version": 1, "profile": "rust-cli" }\n' > "$ws/.claude-profiles"
assert_eq "$(read_marker_profile "$ws")" "rust-cli" "old-name marker still read" || exit 1
write_marker_json "$ws" rust-cli
[ -f "$ws/.profiles" ] && [ ! -e "$ws/.claude-profiles" ] || { echo "marker not renamed on write" >&2; exit 1; }

# Rename back-compat: an old-name config is copied forward, original kept.
rm -rf "$HOME/.config/profiles"
mkdir -p "$HOME/.config/claude-profiles"
printf '{\n  "version": 1,\n  "sources": [\n    {\n      "name": "default",\n      "repo": "https://example.com/old.git",\n      "default": true,\n      "profiles": []\n    }\n  ]\n}\n' \
  > "$HOME/.config/claude-profiles/config.json"
assert_eq "$(pcfg_default_repo)" "https://example.com/old.git" "old-name config migrated" || exit 1
[ -f "$HOME/.config/claude-profiles/config.json" ] || { echo "old config should be kept" >&2; exit 1; }
