#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ABWRAP="$ROOT/abwrap"

tmp="$(mktemp -d)"
cleanup() {
  rm -rf "$tmp"
}
trap cleanup EXIT

home="$tmp/home"
project="$tmp/project"
xdg_config="$tmp/config"
xdg_state="$tmp/state"
xdg_data="$tmp/data"
mkdir -p "$home" "$project" "$xdg_config" "$xdg_state" "$xdg_data"

export PATH

fail() {
  printf 'not ok - %s\n' "$*" >&2
  exit 1
}

ok() {
  printf 'ok - %s\n' "$*"
}

assert_contains() {
  local haystack="$1"
  local needle="$2"
  local name="$3"

  if [[ "$haystack" != *"$needle"* ]]; then
    printf 'missing: %s\n' "$needle" >&2
    printf 'output: %s\n' "$haystack" >&2
    fail "$name"
  fi

  ok "$name"
}

run_abwrap() {
  HOME="$home" XDG_CONFIG_HOME="$xdg_config" XDG_STATE_HOME="$xdg_state" XDG_DATA_HOME="$xdg_data" "$ABWRAP" "$@"
}

run_dry() {
  run_abwrap --no-project-config -n -C "$project" "$@"
}

bash -n "$ABWRAP"
ok "bash syntax"

if command -v shellcheck >/dev/null 2>&1; then
  shellcheck "$ABWRAP"
  ok "shellcheck"
else
  ok "shellcheck skipped"
fi

help="$(run_abwrap --help)"
assert_contains "$help" "Sandbox agent work with bubblewrap." "help renders"
assert_contains "$help" "/home/user" "help uses generic home example"

default_cmd="$(run_dry -- bash -lc true)"
assert_contains "$default_cmd" "home: hidden behind tmpfs at $home" "default hides home"
assert_contains "$default_cmd" "$project -> $project" "default project writable"
assert_contains "$default_cmd" "$xdg_state/abwrap/bash -> $xdg_state/abwrap/bash" "default command state"
assert_contains "$default_cmd" "bash -lc true" "default command preserved"

no_net_cmd="$(run_dry --no-net -- bash)"
assert_contains "$no_net_cmd" "network: disabled" "no-net unshares network"

locked_cmd="$(run_dry --profile locked -- bash)"
assert_contains "$locked_cmd" "$project -> $project" "locked project read-only"

rw_dir="$tmp/rw"
ro_dir="$tmp/ro"
mkdir -p "$rw_dir" "$ro_dir"
bind_cmd="$(run_dry -b "$rw_dir" -r "$ro_dir" -- bash)"
assert_contains "$bind_cmd" "$rw_dir -> $rw_dir" "writable bind"
assert_contains "$bind_cmd" "$ro_dir -> $ro_dir" "read-only bind"

persist_cmd="$(run_dry --persist .codex -- codex)"
assert_contains "$persist_cmd" "$xdg_state/abwrap/codex/home/.codex -> $home/.codex" "persist path"

mkdir -p "$xdg_config/abwrap/presets"
cat > "$xdg_config/abwrap/presets/codex" <<'PRESET'
--persist
.codex
---
codex
PRESET
preset_cmd="$(run_abwrap --dry-run -C "$project" -p codex)"
assert_contains "$preset_cmd" "$xdg_state/abwrap/codex/home/.codex -> $home/.codex" "preset args"
assert_contains "$preset_cmd" "codex" "preset command"

mkdir -p "$home/.agents/presets"
cat > "$home/.agents/presets/legacy" <<'PRESET'
---
bash
PRESET
legacy_preset_cmd="$(run_abwrap --dry-run -C "$project" -p legacy)"
assert_contains "$legacy_preset_cmd" "bash" "legacy preset fallback"

generated="$project/generated"
mkdir -p "$generated"
cat > "$project/.abwrap" <<'PROJECT_CONFIG'
rw ./generated
PROJECT_CONFIG
project_config_cmd="$(run_abwrap --yes-project-config --dry-run -C "$project" -- bash 2>/dev/null)"
assert_contains "$project_config_cmd" "$generated -> $generated" "project config bind"

legacy_ssh="$home/.agents/ssh/project"
mkdir -p "$legacy_ssh"
cat > "$project/.abwrap" <<'PROJECT_CONFIG'
ssh-dir ~/.agents/ssh/project
PROJECT_CONFIG
legacy_ssh_config_cmd="$(run_abwrap --yes-project-config --dry-run -C "$project" -- bash 2>/dev/null)"
assert_contains "$legacy_ssh_config_cmd" "writable agent keys: $legacy_ssh -> $home/.ssh" "legacy project ssh-dir"

printf 'all tests passed\n'
