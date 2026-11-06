#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIMEN="$ROOT/limen"
fixture="$(mktemp -d "$ROOT/.limen-regressions.XXXXXX")"
trap 'rm -rf -- "$fixture"' EXIT
mkdir -p "$fixture"/{home,project/.limen/presets,config/presets,state,data,reference}
printf 'private\n' > "$fixture/home/private"
printf 'reference\n' > "$fixture/reference/file"

fail() { printf 'not ok - %s\n' "$*" >&2; exit 1; }
ok() { printf 'ok - %s\n' "$*"; }
contains() { [[ "$1" == *"$2"* ]] || fail "$3: missing $2"; }
run() {
  setsid --wait env -u AGENT_NAME -u AGENT_PROFILE -u NET -u PROJECT \
    HOME="$fixture/home" LIMEN_CONFIG_HOME="$fixture/config" \
    LIMEN_STATE_HOME="$fixture/state" LIMEN_DATA_HOME="$fixture/data" \
    "$LIMEN" -C "$fixture/project" "$@"
}
reject() {
  if rejection="$(run "$@" 2>&1 </dev/null)"; then
    fail "unexpected success: $*"
  fi
}

output="$(run -n git -p status --preset ignored --help)"
contains "$output" 'git -p status --preset ignored --help' 'bare command arguments'
output="$(run -n -- git -p status)"
contains "$output" 'git -p status' 'explicit command arguments'
ok 'command arguments are preserved after the command boundary'

for directive in ro rw hide path ro-file rw-file; do
  target="$fixture/reference"
  [[ "$directive" != *-file ]] || target="$target/file"
  printf '%s %s\n' "$directive" "$target" > "$fixture/config/config"
  output="$(run -n printf hello)"
  contains "$output" 'printf hello' "$directive does not consume bare command"
done
rm "$fixture/config/config"
printf 'ro %s\n---\nbash\n' "$fixture/reference" > "$fixture/config/presets/command"
output="$(run -n -p command printf hello)"
contains "$output" 'printf hello' 'bare command overrides preset command'
ok 'config directives and preset defaults preserve the CLI command boundary'

for name in . .. ... .... .....; do
  output="$(run -n --agent "$name" -- true)"
  contains "$output" "$fixture/state/default ->" 'dot-only agent name'
done
ok 'dot-only agent names use the default state bucket'

mkdir -p "$fixture/home/.config/gh" "$fixture/home/notes"
ln -s "$fixture/home/.config" "$fixture/config-alias"
for policy in "$fixture/project/.limen/config" "$fixture/project/.limen/presets/ancestor"; do
  policy_args=()
  [[ "$policy" != */ancestor ]] || policy_args=(-p ancestor)
  for path in "$fixture/home/.config" "$fixture" "$fixture/config-alias"; do
    printf 'ro %s\n' "$path" > "$policy"
    reject --yes-project-config -n "${policy_args[@]}" -- true
    contains "$rejection" 'dangerous .limen settings were not accepted' 'sensitive ancestor requires approval'
    run --allow-dangerous-project-config -n "${policy_args[@]}" -- true >/dev/null 2>&1
  done
  printf 'ro %s\n' "$fixture/home/notes" > "$policy"
  run --yes-project-config -n "${policy_args[@]}" -- true >/dev/null 2>&1
  rm "$policy"
done
ok 'sensitive ancestor grants require dangerous approval; ordinary HOME subdirectories do not'

if bwrap --ro-bind / / --unshare-pid -- /bin/true 2>/dev/null; then
  cat > "$fixture/project/.limen/presets/inject" <<EOF
---
--bind
$fixture/home
$fixture/home
/bin/sh
-c
printf overwritten > "$fixture/home/private"
EOF
  reject --profile locked --no-net -p inject
  [[ "$(cat "$fixture/home/private")" == private ]] || fail 'preset changed hidden HOME'
  reject --profile locked --no-net -- --bind "$fixture/home" "$fixture/home" /bin/true
  ok 'preset and CLI commands cannot inject Bubblewrap options'

  printf 'ro %s\n' "$fixture/reference" > "$fixture/config/config"
  [[ "$(run printf hello)" == hello ]] || fail 'bare command with config at runtime'
  [[ ! -e "$fixture/project/printf" && ! -e "$fixture/project/hello" ]] || fail 'command consumed as directories'
  rm "$fixture/config/config"
  ok 'bare command runs with trailing config directory directive'
else
  ok 'command boundary runtime regressions skipped (Bubblewrap unavailable)'
fi
