#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIMEN="$ROOT/limen"

tmp="$(mktemp -d)"
runtime_file=""
device_test_root=""
runtime_bind_root=""
runtime_bind_pid=""
runtime_hidden_root=""
runtime_path_root=""
cleanup() {
  if [[ -n "$runtime_bind_pid" ]]; then
    kill "$runtime_bind_pid" 2>/dev/null || true
    wait "$runtime_bind_pid" 2>/dev/null || true
  fi
  [[ -z "$device_test_root" ]] || rm -rf "$device_test_root"
  rm -rf "$tmp"
  if [[ -n "$runtime_file" ]]; then
    rm -f "$runtime_file" "$runtime_file.tmp"
  fi
  if [[ -n "$runtime_bind_root" ]]; then
    rm -rf "$runtime_bind_root"
  fi
  if [[ -n "$runtime_hidden_root" ]]; then
    rm -rf "$runtime_hidden_root"
  fi
  if [[ -n "$runtime_path_root" ]]; then
    rm -rf "$runtime_path_root"
  fi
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

assert_not_contains() {
  local haystack="$1"
  local needle="$2"
  local name="$3"

  if [[ "$haystack" == *"$needle"* ]]; then
    printf 'unexpected: %s\n' "$needle" >&2
    printf 'output: %s\n' "$haystack" >&2
    fail "$name"
  fi

  ok "$name"
}

run_limen() {
  HOME="$home" XDG_CONFIG_HOME="$xdg_config" XDG_STATE_HOME="$xdg_state" XDG_DATA_HOME="$xdg_data" "$LIMEN" "$@"
}

run_limen_no_tty() {
  setsid env HOME="$home" XDG_CONFIG_HOME="$xdg_config" XDG_STATE_HOME="$xdg_state" XDG_DATA_HOME="$xdg_data" \
    "$LIMEN" "$@" </dev/null
}

run_dry() {
  run_limen --no-project-config -n -C "$project" "$@"
}

bash -n "$LIMEN"
ok "bash syntax"

if command -v shellcheck >/dev/null 2>&1; then
  shellcheck "$LIMEN"
  ok "shellcheck"
else
  ok "shellcheck skipped"
fi

help="$(run_limen --help)"
assert_contains "$help" "Sandbox agent work with bubblewrap." "help renders"
assert_contains "$help" "/home/user" "help uses generic home example"
assert_contains "$help" "init [--ssh]" "help includes init"
assert_contains "$help" "--version" "help includes version"
assert_contains "$help" "--dev-bind PATH" "help includes device binds"
assert_contains "$help" "--ro-file FILE..." "help includes read-only files"
assert_contains "$help" "--rw-file FILE..." "help includes writable files"
assert_contains "$help" "--hide DIR..." "help includes hidden directories"
assert_contains "$help" "--path DIR..." "help includes PATH additions"
assert_contains "$help" "--env NAME=VALUE" "help includes environment settings"
assert_contains "$help" "--unset-env NAME" "help includes environment removal"
assert_contains "$help" "-f, --find-config" "help includes config discovery"

version="$(run_limen --version)"
[[ "$version" == "limen 0.1.0" ]] || fail "version output"
ok "version output"

init_project="$tmp/init-project"
mkdir -p "$init_project"
init_output="$(run_limen -C "$init_project" init)"
assert_contains "$init_output" "created .limen/config" "init creates config"
[[ -f "$init_project/.limen/config" ]] || fail "init config file exists"
[[ -d "$init_project/.limen/presets" ]] || fail "init presets dir exists"
[[ ! -e "$init_project/.limen/ssh" ]] || fail "init does not create ssh by default"
assert_contains "$(cat "$init_project/.limen/config")" "ro-file ~/notes/context.md" "init config documents file binds"
assert_contains "$(cat "$init_project/.limen/config")" "hide ~/wiki/private" "init config documents hidden directories"
assert_contains "$(cat "$init_project/.limen/config")" "path ~/tools/bin" "init config documents PATH directories"
assert_contains "$(cat "$init_project/.limen/config")" "env NODE_ENV=development" "init config documents environment settings"
ok "init keeps ssh unchanged"

migrate_project="$tmp/migrate-project"
mkdir -p "$migrate_project"
cat > "$migrate_project/.limen" <<'PROJECT_CONFIG'
rw ./generated
PROJECT_CONFIG
migrate_output="$(run_limen -C "$migrate_project" init)"
assert_contains "$migrate_output" "moved .limen to .limen/config" "init migrates flat config"
[[ -f "$migrate_project/.limen/config" ]] || fail "migrated config file exists"
assert_contains "$(cat "$migrate_project/.limen/config")" "rw ./generated" "migrated config preserved"

ssh_project="$tmp/ssh-project"
mkdir -p "$ssh_project"
ssh_output="$(run_limen -C "$ssh_project" init --ssh 2>&1)"
assert_contains "$ssh_output" "created .limen/ssh/README.md" "init ssh readme"
assert_contains "$ssh_output" "added ssh-dir .limen/ssh to .limen/config" "init ssh config directive"
assert_contains "$ssh_output" "now selects project-local SSH" "init ssh warning"
[[ -f "$ssh_project/.limen/ssh/.gitignore" ]] || fail "init ssh gitignore exists"
assert_contains "$(cat "$ssh_project/.limen/ssh/.gitignore")" "!README.md" "init ssh gitignore content"
assert_contains "$(cat "$ssh_project/.limen/config")" "ssh-dir .limen/ssh" "init ssh config content"

default_cmd="$(run_dry -- bash -lc true)"
assert_contains "$default_cmd" "home: hidden behind tmpfs at $home" "default hides home"
assert_contains "$default_cmd" "$project -> $project" "default project writable"
assert_contains "$default_cmd" "$xdg_state/limen/bash -> $xdg_state/limen/bash" "default command state"
assert_contains "$default_cmd" "bash -lc true" "default command preserved"

custom_state="$tmp/custom-state"
custom_data="$tmp/custom-data"
custom_config="$tmp/custom-config"
custom_cmd="$(
  HOME="$home" \
  LIMEN_CONFIG_HOME="$custom_config" \
  LIMEN_STATE_HOME="$custom_state" \
  LIMEN_DATA_HOME="$custom_data" \
  "$LIMEN" --no-project-config -n -C "$project" -- bash
)"
assert_contains "$custom_cmd" "$custom_state/bash -> $custom_state/bash" "custom state home"
assert_contains "$custom_cmd" "$custom_data/ssh -> $home/.ssh" "custom data home"

agents_home_cmd="$(
  HOME="$home" \
  XDG_CONFIG_HOME="$xdg_config" \
  XDG_STATE_HOME="$xdg_state" \
  XDG_DATA_HOME="$xdg_data" \
  AGENTS_HOME="$tmp/legacy-agents-home" \
  "$LIMEN" --no-project-config -n -C "$project" -- bash
)"
assert_contains "$agents_home_cmd" "$xdg_state/limen/bash -> $xdg_state/limen/bash" "AGENTS_HOME ignored"

no_net_cmd="$(run_dry --no-net -- bash)"
assert_contains "$no_net_cmd" "network: disabled" "no-net unshares network"

no_host_root_cmd="$(run_dry --host-root none -- bash)"
assert_contains "$no_host_root_cmd" "host root: none" "host root none setting"
assert_not_contains "$no_host_root_cmd" "  / -> /" "host root none omits root bind"

system_root_cmd="$(run_dry --host-root system --home read -- bash)"
assert_contains "$system_root_cmd" "host root: system" "system host root setting"
assert_contains "$system_root_cmd" "/usr -> /usr" "system host root includes runtime"
assert_contains "$system_root_cmd" "$home -> $home" "system host root explicitly mounts readable home"
assert_not_contains "$system_root_cmd" "  / -> /" "system host root omits recursive root bind"
assert_not_contains "$system_root_cmd" "  /mnt -> /mnt" "system host root omits external mounts"

no_host_root_alias_cmd="$(run_dry --no-host-root -- bash)"
assert_contains "$no_host_root_alias_cmd" "host root: none" "no-host-root alias"

home_read_no_host_root_cmd="$(run_dry --host-root none --home read -- bash)"
assert_contains "$home_read_no_host_root_cmd" "$home -> $home" "home read explicit without host root"

if [[ -d /lib64 ]]; then
  lib64_no_host_root_cmd="$(run_dry --host-root none --ro /lib64 -- bash)"
  assert_contains "$lib64_no_host_root_cmd" "/lib64 -> /lib64" "host root none preserves bind symlink path"
fi

locked_cmd="$(run_dry --profile locked -- bash)"
assert_contains "$locked_cmd" "$project -> $project" "locked project read-only"

rw_dir="$tmp/rw"
ro_dir="$tmp/ro"
mkdir -p "$rw_dir" "$ro_dir"
bind_cmd="$(run_dry -b "$rw_dir" -r "$ro_dir" -- bash)"
assert_contains "$bind_cmd" "$rw_dir -> $rw_dir" "writable bind"
assert_contains "$bind_cmd" "$ro_dir -> $ro_dir" "read-only bind"

bind_alias_cmd="$(run_dry --rw "$rw_dir" --ro "$ro_dir" -- bash)"
assert_contains "$bind_alias_cmd" "$rw_dir -> $rw_dir" "writable bind alias"
assert_contains "$bind_alias_cmd" "$ro_dir -> $ro_dir" "read-only bind alias"

# Existing ubiquitous devices exercise the feature without MIDI hardware.
device_cmd="$(run_dry --ro "$ro_dir" --dev-bind /dev/null --dev-bind /dev/zero -- bash)"
assert_contains "$device_cmd" 'Device access (read-write, subject to host permissions; DANGEROUS):' 'device access summary'
assert_contains "$device_cmd" 'dev-bind (rw device access) /dev/null -> /dev/null [CLI; DANGEROUS]' 'device CLI provenance'
[[ "$device_cmd" == *'dev (virtual) -> /dev'*'dev-bind (rw device access) /dev/null'* ]] || fail 'device dry-run mount order'
ok 'device dry-run mount order'
for bad_device in /dev /dev/ /dev/shm "$LIMEN" "$tmp/missing-device" \
  /dev/limen-nonexistent-device /dev/null/ /dev/./null /dev/../dev/null \
  /dev//null /dev/null/../zero /dev/stdin /dev/fd/0 \
  dev/null '' '--net' $'/dev/null\n'; do
  if device_error="$(run_dry --dev-bind "$bad_device" -- bash 2>&1)"; then
    fail "invalid device accepted: $bad_device"
  fi
  assert_contains "$device_error" 'dev-bind' "invalid device rejected: $bad_device"
done
if run_dry --dev-bind >/dev/null 2>&1; then fail 'missing device argument accepted'; fi
ok 'missing device argument rejected'
[[ ! -e /dev/limen-nonexistent-device && ! -e "$tmp/missing-device" ]] || fail 'missing device created'
ok 'missing devices never created'

# Exercise files, FIFOs, dangling links and parent aliases *inside* /dev.
if [[ -d /dev/shm && -w /dev/shm ]]; then
  device_test_root="$(mktemp -d /dev/shm/limen-device-test.XXXXXX)"
  touch "$device_test_root/regular"
  mkfifo "$device_test_root/fifo"
  ln -s /dev/null "$device_test_root/link"
  ln -s /dev "$device_test_root/parent"
  ln -s "$device_test_root/missing" "$device_test_root/dangling"
  for bad_device in "$device_test_root" "$device_test_root/regular" \
    "$device_test_root/fifo" "$device_test_root/link" "$device_test_root/parent/null" \
    "$device_test_root/parent/../null" "$device_test_root/dangling"; do
    if run_dry --dev-bind "$bad_device" -- bash >/dev/null 2>&1; then
      fail "non-device or symlink accepted: $bad_device"
    fi
  done
  ok 'device validation rejects files, FIFOs and all symlink components'
else
  ok 'device fixtures under /dev/shm skipped (unavailable or not writable)'
fi

# Inspect arguments passed to Bubblewrap, including default behavior.
mkdir -p "$tmp/device-bwrap"
cat > "$tmp/device-bwrap/bwrap" <<'BWRAP'
#!/usr/bin/env bash
printf '%s\n' "$@"
BWRAP
chmod +x "$tmp/device-bwrap/bwrap"
device_args="$(PATH="$tmp/device-bwrap:$PATH" run_limen --no-project-config -C "$project" \
  --dev-bind /dev/null --dev-bind /dev/zero -- true)"
assert_contains "$device_args" $'--dev\n/dev\n--dev-bind\n/dev/null\n/dev/null\n--dev-bind\n/dev/zero\n/dev/zero\n--proc\n/proc' 'real Bubblewrap argv uses identical device paths after isolated dev'
default_args="$(PATH="$tmp/device-bwrap:$PATH" run_limen --no-project-config -C "$project" -- true)"
assert_not_contains "$default_args" '--dev-bind' 'no device access added by default'
if PATH="$tmp/device-bwrap:$PATH" run_limen --no-project-config -C "$project" \
  --dev-bind /dev/limen-nonexistent-device -- true >/dev/null 2>&1; then
  fail 'normal launch accepted missing device'
fi
[[ ! -e /dev/limen-nonexistent-device ]] || fail 'normal launch created missing device'
ok 'normal launch rejects missing device without creating it'

missing_rw_dir="$tmp/missing-rw"
missing_ro_dir="$tmp/missing-ro"
missing_bind_cmd="$(run_limen_no_tty --no-project-config --dry-run -C "$project" \
  --rw "$missing_rw_dir" --ro "$missing_ro_dir" -- bash 2>&1)"
assert_contains "$missing_bind_cmd" "warning: bind directory is not available: $missing_rw_dir" "missing writable bind warning"
assert_contains "$missing_bind_cmd" "warning: bind directory is not available: $missing_ro_dir" "missing read-only bind warning"
[[ ! -e "$missing_rw_dir" ]] || fail "dry run created missing writable bind"
[[ ! -e "$missing_ro_dir" ]] || fail "dry run created missing read-only bind"
assert_contains "$missing_bind_cmd" "would create bind directory: $missing_rw_dir" "dry run reports planned creation"
ok "dry run leaves missing binds absent"

directory_bind_target="$tmp/directory-bind-target"
rw_directory_link="$home/rw-directory-link"
ro_directory_link="$home/ro-directory-link"
mkdir -p "$directory_bind_target"
ln -s "$directory_bind_target" "$rw_directory_link"
ln -s "$directory_bind_target" "$ro_directory_link"
directory_symlink_bind_cmd="$(run_dry --rw "$rw_directory_link" -- bash)"
assert_contains "$directory_symlink_bind_cmd" "$directory_bind_target -> $rw_directory_link" "writable directory symlink keeps destination"
assert_contains "$directory_symlink_bind_cmd" "$directory_bind_target -> $directory_bind_target" "writable directory symlink exposes canonical target"
assert_contains "$directory_symlink_bind_cmd" "rw $rw_directory_link -> $directory_bind_target [CLI]" "symlink startup summary includes mode and source"
directory_symlink_bind_cmd="$(run_dry --ro "$ro_directory_link" -- bash)"
assert_contains "$directory_symlink_bind_cmd" "$directory_bind_target -> $ro_directory_link" "read-only directory symlink keeps destination"
assert_contains "$directory_symlink_bind_cmd" "$directory_bind_target -> $directory_bind_target" "read-only directory symlink exposes canonical target"
ln -s rw-directory-link "$home/chained-directory-link"
chained_symlink_cmd="$(run_dry --rw "$home/chained-directory-link" -- bash)"
assert_contains "$chained_symlink_cmd" "$directory_bind_target -> $home/chained-directory-link" 'relative symlink chain resolves to final target'

visible_directory_symlink_bind_cmd="$(run_dry --home read --rw "$rw_directory_link" -- bash)"
assert_contains "$visible_directory_symlink_bind_cmd" "$directory_bind_target -> $directory_bind_target" "visible directory symlink uses resolved mountpoint"
assert_not_contains "$visible_directory_symlink_bind_cmd" "$directory_bind_target -> $rw_directory_link" "visible writable directory symlink is not a mountpoint"
assert_not_contains "$visible_directory_symlink_bind_cmd" "$directory_bind_target -> $ro_directory_link" "visible read-only directory symlink is not a mountpoint"

for conflicting_path in "$directory_bind_target" "$ro_directory_link"; do
  if conflict_output="$(run_dry --rw "$rw_directory_link" --ro "$conflicting_path" -- bash 2>&1)"; then
    fail 'opposite modes for symlink target accepted'
  fi
  assert_contains "$conflict_output" 'conflicting symlink permissions:' 'symlink target mode conflict rejected'
done
mkdir -p "$directory_bind_target/private"
printf 'protected\n' > "$directory_bind_target/private/file"
for dir_mode in rw ro; do
  file_mode=ro
  [[ "$dir_mode" != ro ]] || file_mode=rw
  if conflict_output="$(run_dry "--$dir_mode" "$rw_directory_link" \
    "--$file_mode-file" "$directory_bind_target/private/file" -- bash 2>&1)"; then
    fail 'opposite file mode inside symlink target accepted'
  fi
  assert_contains "$conflict_output" 'conflicting symlink and file permissions:' 'symlink file permission conflict rejected'
done
for hidden_path in "$rw_directory_link" "$directory_bind_target" "$directory_bind_target/private"; do
  if conflict_output="$(run_dry --rw "$rw_directory_link" --hide "$hidden_path" -- bash 2>&1)"; then
    fail 'hide overlapping symlink accepted'
  fi
  assert_contains "$conflict_output" 'conflicting symlink and hide:' 'symlink hide conflict rejected'
done

rw_file="$tmp/rw-file"
rw_file_two="$tmp/rw file two"
ro_file="$tmp/ro-file"
ro_file_two="$tmp/ro file two"
printf 'writable\n' > "$rw_file"
printf 'also writable\n' > "$rw_file_two"
printf 'read only\n' > "$ro_file"
printf 'also read only\n' > "$ro_file_two"
file_bind_cmd="$(run_dry --rw-file "$rw_file" "$rw_file_two" --ro-file "$ro_file" "$ro_file_two" -- bash)"
assert_contains "$file_bind_cmd" "Writable host files:" "writable file heading"
assert_contains "$file_bind_cmd" "$rw_file -> $rw_file" "writable file bind"
assert_contains "$file_bind_cmd" "$rw_file_two -> $rw_file_two" "multiple writable file binds"
assert_contains "$file_bind_cmd" "Read-only host files:" "read-only file heading"
assert_contains "$file_bind_cmd" "$ro_file -> $ro_file" "read-only file bind"
assert_contains "$file_bind_cmd" "$ro_file_two -> $ro_file_two" "multiple read-only file binds"

hidden_dir="$tmp/hidden"
hidden_ro_file="$hidden_dir/allowed-read-only"
hidden_rw_file="$hidden_dir/allowed-read-write"
hidden_denied_file="$hidden_dir/denied"
mkdir -p "$hidden_dir"
printf 'read only\n' > "$hidden_ro_file"
printf 'read write\n' > "$hidden_rw_file"
printf 'denied\n' > "$hidden_denied_file"
hidden_cmd="$(run_dry --hide "$hidden_dir" --ro-file "$hidden_ro_file" --rw-file "$hidden_rw_file" -- bash)"
assert_contains "$hidden_cmd" "Hidden host paths:" "hidden paths heading"
assert_contains "$hidden_cmd" "$hidden_dir" "hidden directory"
assert_contains "$hidden_cmd" "$hidden_ro_file -> $hidden_ro_file" "file exposed inside hidden directory"

missing_hidden_dir="$tmp/missing-hidden"
if missing_hidden_cmd="$(run_dry --hide "$missing_hidden_dir" -- bash 2>&1)"; then
  fail "missing hidden directory rejected"
fi
assert_contains "$missing_hidden_cmd" "hidden path is not a directory: $missing_hidden_dir" "missing hidden directory rejected"

if invalid_file_bind_cmd="$(run_dry --rw-file "$rw_dir" -- bash 2>&1)"; then
  fail "directory rejected as writable file"
fi
assert_contains "$invalid_file_bind_cmd" "rw-file source is not a regular file: $rw_dir" "directory rejected as writable file"

missing_file="$tmp/missing-file"
if missing_file_bind_cmd="$(run_dry --ro-file "$missing_file" -- bash 2>&1)"; then
  fail "missing read-only file rejected"
fi
assert_contains "$missing_file_bind_cmd" "ro-file source is not a regular file: $missing_file" "missing read-only file rejected"

path_a="$tmp/path-a"
path_b="$tmp/path-b"
path_c="$tmp/path-c"
path_d="$tmp/path-d"
path_e="$tmp/path-e"
mkdir -p "$path_a" "$path_b" "$path_c" "$path_d" "$path_e" "$xdg_config/limen/presets"
cat > "$xdg_config/limen/config" <<CONFIG
path $path_a
CONFIG
cat > "$xdg_config/limen/presets/path-order" <<PRESET
path $path_b
path $path_c
---
bash
PRESET
path_order_output="$(run_limen --no-project-config --dry-run -C "$project" -p path-order \
  --path "$path_d" --path "$path_e")"
assert_contains "$path_order_output" \
  "  $path_e [CLI]"$'\n'"  $path_d [CLI]"$'\n'"  $path_c [user preset $xdg_config/limen/presets/path-order]"$'\n'"  $path_b [user preset $xdg_config/limen/presets/path-order]"$'\n'"  $path_a [global config $xdg_config/limen/config]" \
  "PATH additions follow layer and declaration precedence"
rm "$xdg_config/limen/config"

cat > "$xdg_config/limen/config" <<CONFIG
path $path_a
CONFIG
path_duplicate_output="$(run_limen --no-project-config --dry-run -C "$project" --path "$path_a" -- bash)"
assert_contains "$path_duplicate_output" \
  "PATH additions (highest precedence first):"$'\n'"  $path_a [CLI]"$'\n'"  (then shared tools" \
  "last duplicate PATH addition wins"
assert_not_contains "$path_duplicate_output" "$path_a [global config" "lower-precedence PATH duplicate removed"
rm "$xdg_config/limen/config"

missing_path="$tmp/missing-path"
missing_path_output="$(run_dry --path "$missing_path" -- bash)"
assert_contains "$missing_path_output" "  $missing_path [CLI]" "missing PATH entry allowed"

cat > "$xdg_config/limen/config" <<'CONFIG'
env COLOR=global-secret
env REMOVE_ME=global-secret
CONFIG
cat > "$xdg_config/limen/presets/env-order" <<'PRESET'
env COLOR=preset-secret
unset-env REMOVE_ME
---
bash
PRESET
env_order_output="$(run_limen --no-project-config --dry-run -C "$project" -p env-order \
  --env COLOR=cli-secret --env EMPTY= --unset-env INHERITED)"
assert_contains "$env_order_output" \
  "  INHERITED [unset; CLI]"$'\n'"  EMPTY=<redacted> [set; CLI]"$'\n'"  COLOR=<redacted> [set; CLI]"$'\n'"  REMOVE_ME [unset; user preset $xdg_config/limen/presets/env-order]" \
  "environment overrides follow per-variable precedence"
assert_not_contains "$env_order_output" "cli-secret" "dry run redacts environment values"
assert_not_contains "$env_order_output" "global-secret" "dry run redacts overridden environment values"
rm "$xdg_config/limen/config"

if managed_env_output="$(run_dry --env PATH=/special/bin -- bash 2>&1)"; then
  fail "managed PATH environment override rejected"
fi
assert_contains "$managed_env_output" "PATH is managed by limen; use path to extend it" "managed PATH environment override rejected"
if invalid_env_output="$(run_dry --env 1INVALID=value -- bash 2>&1)"; then
  fail "invalid environment name rejected"
fi
assert_contains "$invalid_env_output" "invalid environment variable name: 1INVALID" "invalid environment name rejected"

file_symlink="$tmp/file-symlink"
ln -s "$ro_file" "$file_symlink"
if symlink_file_bind_cmd="$(run_dry --ro-file "$file_symlink" -- bash 2>&1)"; then
  fail "symlink file bind rejected"
fi
assert_contains "$symlink_file_bind_cmd" "ro-file source must not be a symlink: $file_symlink" "symlink file bind rejected"

find_root="$home/discovery project"
find_cwd="$find_root/src/components"
mkdir -p "$find_root/.limen/presets" "$find_root/.limen/ssh" "$find_cwd" \
  "$find_root/shared" "$find_root/secrets" "$find_root/bin" "$find_root/hidden" \
  "$find_root/cli-relative" "$find_cwd/global-relative" "$find_cwd/user-relative"
printf 'net off\n' > "$find_root/.limen/config"

find_default="$(run_limen -n -C "$find_cwd" -- bash)"
assert_contains "$find_default" "network: enabled" "parent config ignored without discovery"
assert_not_contains "$find_default" "automatic read-only setup root" "no implicit parent mount"

find_output="$(cd "$find_cwd" && run_limen -f -n -- bash 2>&1)"
assert_contains "$find_output" "using setup $find_root/.limen" "discovery reports selected setup"
assert_contains "$find_output" "working directory: $find_cwd" "discovery preserves cwd"
assert_contains "$find_output" "network: disabled" "discovery loads parent config"
assert_contains "$find_output" "ro $find_root -> $find_root [automatic read-only setup root (--find-config)]" "discovered parent is read-only"
assert_contains "$find_output" "rw $find_cwd -> $find_cwd" "discovery keeps cwd writable"
assert_contains "$find_output" "$xdg_data/limen/ssh -> $home/.ssh" "discovery does not implicitly select project SSH"

find_env="$(PROJECT="$find_cwd" run_limen --find-config -n -- bash 2>&1)"
assert_contains "$find_env" "setup root: $find_root" "discovery starts at PROJECT environment"
find_here="$(run_limen -n -f -C "$find_root" -- bash 2>&1)"
assert_contains "$find_here" "rw $find_root -> $find_root" "setup in cwd keeps existing access"
assert_not_contains "$find_here" "automatic read-only setup root" "setup in cwd needs no extra mount"

for find_args in "-f --no-project-config" "--no-project-config --find-config"; do
  read -r -a find_flags <<< "$find_args"
  find_disabled="$(run_limen -n -C "$find_cwd" "${find_flags[@]}" -- bash 2>&1)"
  assert_contains "$find_disabled" "network: enabled" "no-project-config disables discovery ($find_args)"
  assert_not_contains "$find_disabled" "automatic read-only setup root" "disabled discovery adds no mount ($find_args)"
done
for find_command in -- ""; do
  find_command_args=()
  [[ -z "$find_command" ]] || find_command_args=(--)
  find_command_output="$(run_limen -n -C "$find_cwd" "${find_command_args[@]}" bash -f 2>&1)"
  assert_contains "$find_command_output" "network: enabled" "command -f does not enable discovery ($find_command)"
done
find_after_bind="$(run_limen -n -C "$find_cwd" --ro "$find_root/shared" -f -- bash 2>&1)"
assert_contains "$find_after_bind" "setup root: $find_root" "find-config terminates variadic bind arguments"

find_missing="$tmp/no-setup"
mkdir -p "$find_missing"
if find_missing_output="$(run_limen -n -f -C "$find_missing" -- bash 2>&1)"; then
  fail "discovery without a setup rejected"
fi
assert_contains "$find_missing_output" "no .limen setup found in $find_missing or its parents" "missing setup error"
assert_contains "$(run_limen -f -C "$find_missing" --help)" "Usage:" "help does not require a setup"

printf 'profile locked\n' > "$find_root/src/.limen"
find_nearest="$(run_limen -n --find-config -C "$find_cwd" -- bash 2>&1)"
assert_contains "$find_nearest" "setup root: $find_root/src" "nearest flat setup wins"
assert_contains "$find_nearest" "network: enabled" "ancestor configs are not merged"
assert_contains "$find_nearest" "ro $find_cwd -> $find_cwd" "discovery respects locked profile"
rm "$find_root/src/.limen"
mkdir -p "$find_root/src/.limen/presets"
printf 'net off\n---\nsh\n' > "$find_root/src/.limen/presets/find-nearest"
printf '%s\n' '---' 'bash' > "$find_root/.limen/presets/find-parent-only"
find_presets_only="$(run_limen --yes-project-config -n -f -C "$find_cwd" -p find-nearest 2>&1)"
assert_contains "$find_presets_only" "project $find_root/src/.limen/presets/find-nearest" "presets-only setup selected"
if find_no_fallback="$(run_limen -n -f -C "$find_cwd" -p find-parent-only 2>&1)"; then
  fail "missing preset does not search further ancestors"
fi
assert_contains "$find_no_fallback" "preset not found:" "missing nearest preset fails"
rm -r "$find_root/src/.limen"
ln -s "$find_root/.limen/config" "$find_root/src/.limen"
if find_invalid="$(run_limen -n -f -C "$find_cwd" -- bash 2>&1)"; then
  fail "invalid nearest setup rejected"
fi
assert_contains "$find_invalid" ".limen must be a regular file or directory:" "invalid nearest setup does not fall back"
rm "$find_root/src/.limen"

printf 'context\n' > "$find_root/context.txt"
printf 'result\n' > "$find_root/result.txt"
cat > "$find_root/.limen/config" <<'CONFIG'
rw .
ro ./secrets
hide ./hidden
ro-file ./context.txt
rw-file ./result.txt
ssh-dir .limen/ssh
CONFIG
if find_unapproved="$(run_limen_no_tty -n -f -C "$find_cwd" -- bash 2>&1)"; then
  fail "discovered config still requires approval"
fi
assert_contains "$find_unapproved" ".limen binds were not accepted" "discovery does not approve config"
find_rw="$(run_limen --yes-project-config -n -f -C "$find_cwd" --cwd read -- bash 2>&1)"
find_auto="ro $find_root -> $find_root [automatic read-only setup root (--find-config)]"
find_explicit="rw $find_root -> $find_root [project config $find_root/.limen/config]"
[[ "$find_rw" == *"$find_auto"*"$find_explicit"*"ro $find_cwd -> $find_cwd"* ]] || fail "explicit parent rw overrides automatic ro before cwd restriction"
ok "explicit parent rw overrides automatic ro before cwd restriction"
assert_contains "$find_rw" "ro $find_root/secrets -> $find_root/secrets" "relative child restriction uses setup root"
assert_contains "$find_rw" "$find_root/context.txt -> $find_root/context.txt" "relative read-only file uses setup root"
assert_contains "$find_rw" "$find_root/result.txt -> $find_root/result.txt" "relative writable file uses setup root"
assert_contains "$find_rw" "tmpfs (virtual) -> $find_root/hidden" "relative hidden directory uses setup root"
assert_contains "$find_rw" "$find_root/.limen/ssh -> $home/.ssh" "discovered SSH resolves from setup root with normal approval"

printf 'ro ./shared\n---\nbash\n' > "$find_root/.limen/presets/find-parent"
printf 'ro ./user-relative\n---\nsh\n' > "$xdg_config/limen/presets/find-parent"
find_preset="$(run_limen --yes-project-config -n -f -C "$find_cwd" -p find-parent 2>&1)"
assert_contains "$find_preset" "ro $find_root/shared -> $find_root/shared [project preset" "discovered preset paths use setup root"
assert_not_contains "$find_preset" "user-relative" "discovered project preset wins over user preset"

printf 'ro ./global-relative\n' > "$xdg_config/limen/config"
printf 'ro ./user-relative\n---\nbash\n' > "$xdg_config/limen/presets/find-user"
find_path_bases="$(cd "$find_root" && run_limen --yes-project-config -n --find-config \
  -C src/components -p find-user --ro ./cli-relative -- bash 2>&1)"
assert_contains "$find_path_bases" "ro $find_cwd/global-relative -> $find_cwd/global-relative" "global config paths keep project base"
assert_contains "$find_path_bases" "ro $find_cwd/user-relative -> $find_cwd/user-relative" "user preset paths keep project base"
assert_contains "$find_path_bases" "ro $find_root/cli-relative -> $find_root/cli-relative [CLI]" "CLI paths keep invocation directory base"
rm "$xdg_config/limen/config"

printf 'path ./bin\n' > "$find_root/.limen/presets/find-dangerous"
if find_dangerous="$(run_limen_no_tty --yes-project-config -n -f -C "$find_cwd" -p find-dangerous -- bash 2>&1)"; then
  fail "discovered dangerous preset requires approval"
fi
assert_contains "$find_dangerous" "dangerous .limen settings were not accepted" "dangerous discovered preset still checked"
find_path="$(run_limen --allow-dangerous-project-config -n -f -C "$find_cwd" -p find-dangerous -- bash 2>&1)"
assert_contains "$find_path" "$find_root/bin [project preset" "discovered preset PATH uses setup root"

if command -v bwrap >/dev/null 2>&1 && bwrap --ro-bind / / -- true >/dev/null 2>&1; then
  run_limen --no-project-config -C "$ROOT" --dev-bind /dev/zero -- \
    /bin/sh -c 'test -c /dev/zero && test "$(head -c 4 /dev/zero | wc -c)" -eq 4'
  ok 'device bind works in Bubblewrap at runtime'
  runtime_path_root="$(mktemp -d "$ROOT/.limen-runtime-path.XXXXXX")"
  runtime_path_low="$runtime_path_root/low"
  runtime_path_high="$runtime_path_root/high"
  mkdir -p "$runtime_path_low" "$runtime_path_high"
  printf '#!/bin/sh\nprintf "lower"\n' > "$runtime_path_low/limen-path-order"
  printf '#!/bin/sh\nprintf "higher"\n' > "$runtime_path_high/limen-path-order"
  chmod 755 "$runtime_path_low/limen-path-order" "$runtime_path_high/limen-path-order"
  path_runtime_output="$(run_limen --no-project-config -C "$ROOT" --cwd read \
    --rw "$runtime_path_high" --path "$runtime_path_low" --path "$runtime_path_high" -- limen-path-order)"
  [[ "$path_runtime_output" == higher ]] || fail "later PATH directory runtime precedence"
  touch_output="$(run_limen --no-project-config -C "$ROOT" --cwd read \
    --rw "$runtime_path_high" --path "$runtime_path_high" -- \
    /bin/sh -c 'touch "$1/created"; test -f "$1/created"; printf writable' sh "$runtime_path_high")"
  [[ "$touch_output" == writable ]] || fail "writable PATH directory runtime access"
  ok "PATH directory runtime precedence and write access"

  env_runtime_output="$(LIMEN_TEST_REMOVE=host run_limen --no-project-config -C "$ROOT" \
    --env LIMEN_TEST_SET=inside --unset-env LIMEN_TEST_REMOVE -- \
    /bin/sh -c 'test "$LIMEN_TEST_SET" = inside; test -z "${LIMEN_TEST_REMOVE+x}"; printf environment')"
  [[ "$env_runtime_output" == environment ]] || fail "environment set and unset runtime behavior"
  ok "environment set and unset runtime behavior"

  runtime_hidden_root="$(mktemp -d "$ROOT/.limen-runtime-hidden.XXXXXX")"
  runtime_find_root="$runtime_hidden_root/discovery"
  runtime_find_cwd="$runtime_find_root/src/component"
  mkdir -p "$runtime_find_cwd" "$runtime_find_root/.limen" "$runtime_find_root/sibling"
  printf 'context\n' > "$runtime_find_root/context"
  : > "$runtime_find_root/.limen/config"
  for find_host_mode in read system none; do
    find_runtime_args=()
    if [[ "$find_host_mode" == none ]]; then
      find_runtime_args=(--ro /usr /bin /lib)
      [[ ! -d /lib64 ]] || find_runtime_args+=(/lib64)
    fi
    run_limen -f -C "$runtime_find_cwd" --host-root "$find_host_mode" "${find_runtime_args[@]}" -- /bin/sh -ec '
      test "$PWD" = "$1"
      test "$(cat "$2/context")" = context
      touch ./allowed
      ! touch "$2/sibling/denied" 2>/dev/null
    ' sh "$runtime_find_cwd" "$runtime_find_root"
    ok "discovery preserves cwd and enforces read-only parent (host root $find_host_mode)"
  done
  printf 'rw .\nro ./sibling\n' > "$runtime_find_root/.limen/config"
  run_limen --yes-project-config -f -C "$runtime_find_cwd" -- /bin/sh -ec '
    test "$PWD" = "$1"
    touch "$2/allowed"
    touch ./allowed
    ! touch "$2/sibling/denied" 2>/dev/null
  ' sh "$runtime_find_cwd" "$runtime_find_root"
  ok "discovered config rw overrides automatic ro and preserves child restriction"
  run_limen --yes-project-config -f -C "$runtime_find_cwd" --cwd read -- /bin/sh -ec '
    touch "$1/parent-allowed"
    ! touch ./denied 2>/dev/null
  ' sh "$runtime_find_root"
  ok "discovered writable root preserves explicit read-only cwd"

  runtime_find_target="$runtime_hidden_root/discovery-target"
  mkdir -p "$runtime_find_target"
  ln -s ../discovery-target "$runtime_find_root/shared-link"
  printf 'rw ./shared-link\n' > "$runtime_find_root/.limen/config"
  HOME="$runtime_hidden_root" XDG_CONFIG_HOME="$xdg_config" \
    XDG_STATE_HOME="$xdg_state" XDG_DATA_HOME="$xdg_data" \
    "$LIMEN" --yes-project-config -f -C "$runtime_find_cwd" --host-root system -- /bin/sh -ec '
      test "$PWD" = "$1"
      test "$(cat "$2/context")" = context
      touch "$2/shared-link/allowed"
      test -f "$3/allowed"
      ! touch "$2/denied" 2>/dev/null
    ' sh "$runtime_find_cwd" "$runtime_find_root" "$runtime_find_target"
  ok "discovered parent exposes context and symlinks under hidden HOME"

  runtime_project="$runtime_hidden_root/project"
  mkdir -p "$runtime_project/restricted" "$runtime_hidden_root/sibling"
  run_limen --no-project-config -C "$runtime_project" --ro "$runtime_hidden_root" \
    --ro "$runtime_project/restricted" -- /bin/sh -c '
      touch "$1/writable" &&
      ! touch "$2/sibling/denied" 2>/dev/null &&
      ! touch "$1/restricted/denied" 2>/dev/null
    ' sh "$runtime_project" "$runtime_hidden_root"
  ok "read-only parent preserves writable project and restricted child"
  run_limen --no-project-config -C "$runtime_project" --ro "$runtime_hidden_root" \
    --ro "$runtime_project" -- /bin/sh -c '! touch "$1/denied" 2>/dev/null' sh "$runtime_project"
  ok "explicit project restriction overrides writable default"
  run_limen --no-project-config -C "$runtime_project" --cwd read --rw "$runtime_hidden_root" \
    --rw "$runtime_project/restricted" -- /bin/sh -c '
      ! touch "$1/denied" 2>/dev/null && touch "$1/restricted/allowed"
    ' sh "$runtime_project"
  ok "writable parent preserves read-only project and writable child"
  runtime_hidden_ro_file="$runtime_hidden_root/allowed-read-only"
  runtime_hidden_rw_file="$runtime_hidden_root/allowed-read-write"
  runtime_hidden_denied_file="$runtime_hidden_root/denied"
  printf 'read only\n' > "$runtime_hidden_ro_file"
  printf 'read write\n' > "$runtime_hidden_rw_file"
  printf 'denied\n' > "$runtime_hidden_denied_file"

  run_limen --no-project-config -C "$ROOT" --hide "$runtime_hidden_root" \
    --ro-file "$runtime_hidden_ro_file" --rw-file "$runtime_hidden_rw_file" -- \
    /bin/sh -c 'test -f "$1" && test -f "$2" && test ! -e "$3"' \
    sh "$runtime_hidden_ro_file" "$runtime_hidden_rw_file" "$runtime_hidden_denied_file"
  ok "hidden directory file exceptions"

  if run_limen --no-project-config -C "$ROOT" --hide "$runtime_hidden_root" -- \
    /bin/sh -c 'touch "$1/new"' sh "$runtime_hidden_root" >/dev/null 2>&1; then
    fail "hidden directory is read-only"
  fi
  ok "hidden directory is read-only"

  if run_limen --no-project-config -C "$ROOT" --hide "$runtime_hidden_root" \
    --ro-file "$runtime_hidden_ro_file" -- /bin/sh -c 'printf changed > "$1"' \
    sh "$runtime_hidden_ro_file" >/dev/null 2>&1; then
    fail "read-only exception inside hidden directory"
  fi
  [[ "$(cat "$runtime_hidden_ro_file")" == "read only" ]] || fail "hidden read-only exception unchanged"
  ok "hidden directory read-only file exception"

  run_limen --no-project-config -C "$ROOT" --hide "$runtime_hidden_root" \
    --rw-file "$runtime_hidden_rw_file" -- /bin/sh -c 'printf changed > "$1"' sh "$runtime_hidden_rw_file"
  [[ "$(cat "$runtime_hidden_rw_file")" == "changed" ]] || fail "hidden writable exception updated"
  ok "hidden directory writable file exception"

  runtime_file="$(mktemp "$ROOT/.limen-runtime-file.XXXXXX")"
  printf 'before\n' > "$runtime_file"
  run_limen --no-project-config -C "$ROOT" --rw-file "$runtime_file" -- \
    bash -c 'printf "after-direct\n" > "$1"' bash "$runtime_file"
  [[ "$(cat "$runtime_file")" == "after-direct" ]] || fail "writable file direct update"
  ok "writable file direct update"

  if run_limen --no-project-config -C "$ROOT" --ro-file "$runtime_file" -- \
    bash -c 'printf "not-written\n" > "$1"' bash "$runtime_file" >/dev/null 2>&1; then
    fail "read-only file runtime enforcement"
  fi
  [[ "$(cat "$runtime_file")" == "after-direct" ]] || fail "read-only file remained unchanged"
  ok "read-only file runtime enforcement"

  run_limen --no-project-config -C "$ROOT" --cwd read --rw-file "$runtime_file" -- \
    bash -c 'printf "writable-exception\n" > "$1"' bash "$runtime_file"
  [[ "$(cat "$runtime_file")" == "writable-exception" ]] || fail "writable file overrides read-only project"
  ok "writable file overrides read-only project"

  if run_limen --no-project-config -C "$ROOT" --rw-file "$runtime_file" --ro-file "$runtime_file" -- \
    bash -c 'printf "not-written\n" > "$1"' bash "$runtime_file" >/dev/null 2>&1; then
    fail "read-only file wins duplicate file modes"
  fi
  [[ "$(cat "$runtime_file")" == "writable-exception" ]] || fail "duplicate file modes left host file unchanged"
  ok "read-only file wins duplicate file modes"

  if run_limen --no-project-config -C "$ROOT" --rw-file "$runtime_file" -- \
    bash -c 'printf "replacement\n" > "$1.tmp"; mv "$1.tmp" "$1"' bash "$runtime_file" >/dev/null 2>&1; then
    fail "writable file atomic replacement rejected"
  fi
  [[ "$(cat "$runtime_file")" == "writable-exception" ]] || fail "atomic replacement left bound file unchanged"
  ok "writable file atomic replacement rejected"

  runtime_bind_root="$(mktemp -d "$ROOT/.limen-runtime-bind.XXXXXX")"
  runtime_bind_home="$runtime_bind_root/home"
  runtime_bind_project="$runtime_bind_root/project"
  runtime_bind_target="$runtime_bind_root/target"
  runtime_bind_link="$runtime_bind_home/synced"
  mkdir -p "$runtime_bind_home/.ssh" "$runtime_bind_project" "$runtime_bind_target"
  ln -s "$runtime_bind_target" "$runtime_bind_link"
  printf 'rw %s\n' "$runtime_bind_link" > "$runtime_bind_project/.limen"
  HOME="$runtime_bind_home" \
    XDG_CONFIG_HOME="$runtime_bind_home/.config" \
    XDG_STATE_HOME="$runtime_bind_home/.local/state" \
    XDG_DATA_HOME="$runtime_bind_home/.local/share" \
    "$LIMEN" --yes-project-config -C "$runtime_bind_project" -- \
    /bin/sh -c 'printf "through-link\n" > "$1/result"' sh "$runtime_bind_link"
  [[ "$(cat "$runtime_bind_target/result")" == "through-link" ]] || fail "project config directory symlink runtime bind"
  ok "hidden home directory symlink runtime bind"

  # A visible parent preserves the link, but HOME can hide an intermediate
  # symlink in its target (agents/tool -> ../prj/tool -> Nextcloud/prj/tool).
  mkdir -p "$runtime_bind_home/agents/project" "$runtime_bind_home/Nextcloud/prj/tool"
  ln -s Nextcloud/prj "$runtime_bind_home/prj"
  ln -s ../prj/tool "$runtime_bind_home/agents/tool"
  printf 'reference\n' > "$runtime_bind_home/Nextcloud/prj/tool/input"
  for parent_order in before after; do
    parent_bind_args=(--ro "$runtime_bind_home/agents" "$runtime_bind_home/agents/tool")
    if [[ "$parent_order" == after ]]; then
      parent_bind_args=(--ro "$runtime_bind_home/agents/tool" "$runtime_bind_home/agents")
    fi
    HOME="$runtime_bind_home" XDG_CONFIG_HOME="$runtime_bind_home/.config" \
      XDG_STATE_HOME="$runtime_bind_home/.local/state" XDG_DATA_HOME="$runtime_bind_home/.local/share" \
      "$LIMEN" --no-project-config -C "$runtime_bind_home/agents/project" \
      "${parent_bind_args[@]}" --ro "$runtime_bind_home/Nextcloud/prj/tool" -- \
      /bin/sh -ec 'touch "$1/writable"; for p in "$2" "$3"; do
        test "$(cat "$p/input")" = reference
        if touch "$p/denied" 2>/dev/null; then exit 1; fi
      done' sh "$runtime_bind_home/agents/project" \
      "$runtime_bind_home/agents/tool" "$runtime_bind_home/Nextcloud/prj/tool"
    ok "bound parent $parent_order chained symlink preserves access and permissions"
  done

  symlink_runtime_dirs=(/usr /bin /lib)
  [[ ! -e /lib64 ]] || symlink_runtime_dirs+=(/lib64)
  for symlink_home in hidden read; do
    for symlink_root in read none; do
      symlink_runtime_args=(--no-project-config --home "$symlink_home" --host-root "$symlink_root"
        --agent-tools none -C "$runtime_bind_project")
      if [[ "$symlink_root" == none ]]; then
        symlink_runtime_args+=(--ro "${symlink_runtime_dirs[@]}")
      fi
      HOME="$runtime_bind_home" XDG_CONFIG_HOME="$runtime_bind_home/.config" \
        XDG_STATE_HOME="$runtime_bind_home/.local/state" XDG_DATA_HOME="$runtime_bind_home/.local/share" \
        "$LIMEN" "${symlink_runtime_args[@]}" --rw "$runtime_bind_link" -- \
        /bin/sh -c 'printf same > "$1/both-paths"; test "$(cat "$2/both-paths")" = same; printf updated > "$2/both-paths"; test "$(cat "$1/both-paths")" = updated' \
        sh "$runtime_bind_link" "$runtime_bind_target"
      HOME="$runtime_bind_home" XDG_CONFIG_HOME="$runtime_bind_home/.config" \
        XDG_STATE_HOME="$runtime_bind_home/.local/state" XDG_DATA_HOME="$runtime_bind_home/.local/share" \
        "$LIMEN" "${symlink_runtime_args[@]}" --ro "$runtime_bind_link" -- \
        /bin/sh -c 'for p in "$1" "$2"; do test "$(cat "$p/both-paths")" = updated || exit 1; if (printf denied > "$p/both-paths") 2>/dev/null; then exit 1; fi; done' \
        sh "$runtime_bind_link" "$runtime_bind_target"
      ok "both symlink paths enforce rw and ro (home $symlink_home, root $symlink_root)"
    done
  done

  HOME="$runtime_bind_home" \
    XDG_CONFIG_HOME="$runtime_bind_home/.config" \
    XDG_STATE_HOME="$runtime_bind_home/.local/state" \
    XDG_DATA_HOME="$runtime_bind_home/.local/share" \
    "$LIMEN" --yes-project-config --home read -C "$runtime_bind_project" -- \
    /bin/sh -c 'touch "$1/first-ready"; while [ ! -e "$1/release" ]; do sleep 0.05; done' sh "$runtime_bind_link" &
  runtime_bind_pid=$!
  for _ in {1..100}; do
    [[ -e "$runtime_bind_target/first-ready" ]] && break
    sleep 0.05
  done
  [[ -e "$runtime_bind_target/first-ready" ]] || fail "first visible symlink session started"
  HOME="$runtime_bind_home" \
    XDG_CONFIG_HOME="$runtime_bind_home/.config" \
    XDG_STATE_HOME="$runtime_bind_home/.local/state" \
    XDG_DATA_HOME="$runtime_bind_home/.local/share" \
    "$LIMEN" --yes-project-config --home read -C "$runtime_bind_project" -- \
    /bin/sh -c 'printf "concurrent\n" > "$1/concurrent"' sh "$runtime_bind_link"
  touch "$runtime_bind_target/release"
  wait "$runtime_bind_pid"
  runtime_bind_pid=""
  [[ "$(cat "$runtime_bind_target/concurrent")" == "concurrent" ]] || fail "concurrent visible symlink directory bind"
  ok "visible home directory symlink concurrent runtime binds"

  ln -s "$runtime_bind_target" "$runtime_bind_home/.tools"
  for tools_home_mode in hidden read; do
    tools_output="$(HOME="$runtime_bind_home" \
      XDG_CONFIG_HOME="$runtime_bind_home/.config" \
      XDG_STATE_HOME="$runtime_bind_home/.local/state" \
      XDG_DATA_HOME="$runtime_bind_home/.local/share" \
      "$LIMEN" --no-project-config --home "$tools_home_mode" -C "$runtime_bind_project" -- \
      /bin/sh -c 'cat "$HOME/.tools/result"')"
    [[ "$tools_output" == through-link ]] || fail "symlinked .tools runtime ($tools_home_mode)"
    ok "symlinked .tools runtime ($tools_home_mode)"
  done

  run_limen_no_tty --no-project-config -C "$ROOT" --rw "$missing_rw_dir" --ro "$missing_ro_dir" -- true
  [[ -d "$missing_rw_dir" && -d "$missing_ro_dir" ]] || fail "normal launch creates missing binds"
  ok "normal launch creates missing binds after validation"

  system_root_output="$(
    run_limen --no-project-config -C "$ROOT" --host-root system -- \
      /bin/sh -c 'test ! -e /mnt && test ! -e /media && test -r /etc/passwd && test -f ./limen && printf system-root-runtime'
  )"
  [[ "$system_root_output" == system-root-runtime ]] || fail "system root runtime"
  ok "system root starts with runtime and project but without external mounts"

  host_root_runtime_binds=(/usr /bin /lib)
  if [[ -e /lib64 ]]; then
    host_root_runtime_binds+=(/lib64)
  fi
  host_root_none_output="$(
    run_limen --no-project-config -C "$ROOT" --host-root none \
      --agent-tools none --ro "${host_root_runtime_binds[@]}" -- \
      /bin/sh -c 'printf "host-root-none-runtime\n"'
  )"
  [[ "$host_root_none_output" == "host-root-none-runtime" ]] || fail "host root none runtime binds"
  ok "host root none runtime binds"

  inherited_environment_output="$(
    LIMEN_TEST_INHERITED_ENV=visible \
      run_limen --no-project-config -C "$ROOT" --agent-tools none -- \
      /bin/sh -c 'printf "%s\n" "$LIMEN_TEST_INHERITED_ENV"'
  )"
  [[ "$inherited_environment_output" == "visible" ]] || fail "environment inherited"
  ok "environment inherited"
else
  ok "hidden directory runtime checks skipped"
  ok "file bind runtime checks skipped"
  ok "hidden home directory symlink runtime bind skipped"
  ok "visible home directory symlink concurrent runtime binds skipped"
  ok "system host root runtime checks skipped"
  ok "host root none runtime binds skipped"
  ok "environment inherited runtime check skipped"
fi

persist_cmd="$(run_dry --persist .codex -- codex)"
assert_contains "$persist_cmd" "$xdg_state/limen/codex/home/.codex -> $home/.codex" "persist path"

mkdir -p "$xdg_config/limen/presets"
cat > "$xdg_config/limen/config" <<'CONFIG'
host-root none
CONFIG
global_config_cmd="$(run_limen --no-project-config -n -C "$project" -- bash)"
assert_contains "$global_config_cmd" "host root: none" "global config loaded"
rm "$xdg_config/limen/config"

cat > "$xdg_config/limen/presets/codex" <<'PRESET'
persist .codex
---
codex
PRESET
preset_cmd="$(run_limen --dry-run -C "$project" -p codex)"
assert_contains "$preset_cmd" "$xdg_state/limen/codex/home/.codex -> $home/.codex" "preset args"
assert_contains "$preset_cmd" "codex" "preset command"

cat > "$xdg_config/limen/presets/old" <<'PRESET'
--persist
.codex
PRESET
if run_limen --dry-run -C "$project" -p old >/dev/null 2>&1; then
  fail "old preset syntax rejected"
fi
ok "old preset syntax rejected"

mkdir -p "$home/.agents/presets"
cat > "$home/.agents/presets/legacy" <<'PRESET'
---
bash
PRESET
if run_limen --dry-run -C "$project" -p legacy >/dev/null 2>&1; then
  fail "legacy preset fallback disabled"
fi
ok "legacy preset fallback disabled"

generated="$project/generated"
generated_target="$tmp/generated-target"
generated_link="$project/generated-link"
mkdir -p "$generated"
mkdir -p "$generated_target"
ln -s "$generated_target" "$generated_link"
project_input="$project/input.txt"
project_output="$project/output.txt"
project_private="$project/private"
project_private_file="$project_private/allowed.txt"
mkdir -p "$project_private"
printf 'input\n' > "$project_input"
printf 'output\n' > "$project_output"
printf 'allowed\n' > "$project_private_file"
cat > "$project/.limen" <<'PROJECT_CONFIG'
rw ./generated
rw ./generated-link
hide ./private
ro-file ./input.txt
ro-file ./private/allowed.txt
rw-file ./output.txt
PROJECT_CONFIG
project_config_cmd="$(run_limen --yes-project-config --dry-run -C "$project" -- bash 2>&1)"
assert_contains "$project_config_cmd" "$generated -> $generated" "project config bind"
assert_contains "$project_config_cmd" "$generated_target -> $generated_target" "visible project directory symlink uses resolved mountpoint"
assert_not_contains "$project_config_cmd" "$generated_target -> $generated_link" "visible project directory symlink is not a mountpoint"
assert_contains "$project_config_cmd" "resolved host source: $generated_target" "project config reports directory symlink source"
assert_contains "$project_config_cmd" "Hidden host paths:" "project config hidden directory heading"
assert_contains "$project_config_cmd" "$project_private" "project config hidden directory"
assert_contains "$project_config_cmd" "Read-only files:" "project config read-only file prompt"
assert_contains "$project_config_cmd" "$project_input -> $project_input" "project config read-only file"
assert_contains "$project_config_cmd" "$project_private_file -> $project_private_file" "project config hidden file exception"
assert_contains "$project_config_cmd" "Read-write files:" "project config writable file prompt"
assert_contains "$project_config_cmd" "$project_output -> $project_output" "project config writable file"

mkdir -p "$home/.ssh"
sensitive_file="$home/.ssh/id_test"
printf 'not a real key\n' > "$sensitive_file"
sensitive_directory_link="$project/sensitive-directory-link"
ln -s "$home/.ssh" "$sensitive_directory_link"
cat > "$project/.limen" <<'PROJECT_CONFIG'
rw ./sensitive-directory-link
PROJECT_CONFIG
if run_limen --yes-project-config --dry-run -C "$project" -- bash >/dev/null 2>&1; then
  fail "symlinked sensitive project directory requires dangerous approval"
fi
ok "symlinked sensitive project directory requires dangerous approval"
cat > "$project/.limen" <<'PROJECT_CONFIG'
ro-file ~/.ssh/id_test
PROJECT_CONFIG
if run_limen --yes-project-config --dry-run -C "$project" -- bash >/dev/null 2>&1; then
  fail "sensitive project file requires dangerous approval"
fi
ok "sensitive project file requires dangerous approval"
dangerous_file_cmd="$(run_limen --allow-dangerous-project-config --dry-run -C "$project" -- bash 2>&1)"
assert_contains "$dangerous_file_cmd" "$sensitive_file  DANGEROUS" "dangerous project file reported"

legacy_ssh="$home/.agents/ssh/project"
mkdir -p "$legacy_ssh"
cat > "$project/.limen" <<'PROJECT_CONFIG'
ssh-dir ~/.agents/ssh/project
PROJECT_CONFIG
if run_limen --yes-project-config --dry-run -C "$project" -- bash >/dev/null 2>&1; then
  fail "legacy project ssh-dir dangerous"
fi
ok "legacy project ssh-dir dangerous"

mkdir -p "$home/.agents/skills"
cat > "$project/.limen" <<'PROJECT_CONFIG'
ro ~/.agents/skills
PROJECT_CONFIG
skills_config_cmd="$(run_limen --yes-project-config --dry-run -C "$project" -- bash 2>/dev/null)"
assert_contains "$skills_config_cmd" "$home/.agents/skills -> $home/.agents/skills" "agents skills not limen legacy"

rm "$project/.limen"
mkdir -p "$project/.limen/presets" "$project/.limen/ssh"
cat > "$project/.limen/config" <<'PROJECT_CONFIG'
rw ./generated
PROJECT_CONFIG
expanded_config_cmd="$(run_limen --yes-project-config --dry-run -C "$project" -- bash 2>/dev/null)"
assert_contains "$expanded_config_cmd" "$generated -> $generated" "expanded project config"
assert_contains "$expanded_config_cmd" "$xdg_data/limen/ssh -> $home/.ssh" "project ssh dir not implicit"
cat > "$project/.limen/config" <<'PROJECT_CONFIG'
rw ./generated
ssh-dir .limen/ssh
PROJECT_CONFIG
explicit_ssh_cmd="$(run_limen --yes-project-config --dry-run -C "$project" -- bash 2>/dev/null)"
assert_contains "$explicit_ssh_cmd" "$project/.limen/ssh -> $home/.ssh" "project ssh directive"

cat > "$project/.limen/config" <<'PROJECT_CONFIG'
# Missing bind source should report this file and line.
rw ./missing-from-project-config
PROJECT_CONFIG
missing_project_config_cmd="$(run_limen_no_tty --yes-project-config --dry-run -C "$project" -- bash 2>&1)"
assert_contains "$missing_project_config_cmd" "warning: bind directory is not available: $project/missing-from-project-config (from $project/.limen/config:2)" "missing project config bind location"
[[ ! -e "$project/missing-from-project-config" ]] || fail "dry run created project config bind"
ok "dry run leaves missing project config bind absent"
cat > "$project/.limen/config" <<'PROJECT_CONFIG'
# Missing file source should report this file and line.
ro-file ./missing-file-from-project-config
PROJECT_CONFIG
if missing_project_file_cmd="$(run_limen --yes-project-config --dry-run -C "$project" -- bash 2>&1)"; then
  fail "missing project config file rejected"
fi
assert_contains "$missing_project_file_cmd" "project config file bind source is not an available regular file: $project/missing-file-from-project-config (from $project/.limen/config:2)" "missing project config file location"
project_file_symlink="$project/input-link.txt"
ln -s "$project_input" "$project_file_symlink"
cat > "$project/.limen/config" <<'PROJECT_CONFIG'
# File bind symlinks should report this file and line.
ro-file ./input-link.txt
PROJECT_CONFIG
if symlink_project_file_cmd="$(run_limen --yes-project-config --dry-run -C "$project" -- bash 2>&1)"; then
  fail "project config file symlink rejected"
fi
assert_contains "$symlink_project_file_cmd" "project config file bind source must not be a symlink: $project_file_symlink (from $project/.limen/config:2)" "project config file symlink location"
cat > "$project/.limen/config" <<'PROJECT_CONFIG'
rw ./generated
ssh-dir .limen/ssh
PROJECT_CONFIG

cat > "$xdg_config/limen/presets/project-wins" <<'PRESET'
persist .user
---
bash
PRESET
cat > "$project/.limen/presets/project-wins" <<'PRESET'
persist .project
---
codex
PRESET
project_preset_cmd="$(run_limen --yes-project-config --dry-run -C "$project" -p project-wins 2>/dev/null)"
assert_contains "$project_preset_cmd" "$xdg_state/limen/codex/home/.project -> $home/.project" "project preset wins"
assert_not_contains "$project_preset_cmd" "$home/.user" "user preset shadowed"

cat > "$xdg_config/limen/presets/missing-bind" <<'PRESET'
# Missing bind source should report this preset and line.
ro ~/missing-from-user-preset
---
bash
PRESET
missing_preset_cmd="$(run_limen_no_tty --no-project-config --dry-run -C "$project" -p missing-bind 2>&1)"
assert_contains "$missing_preset_cmd" "warning: bind directory is not available: $home/missing-from-user-preset (from $xdg_config/limen/presets/missing-bind:2)" "missing preset bind location"
[[ ! -e "$home/missing-from-user-preset" ]] || fail "dry run created preset bind"
ok "dry run leaves missing preset bind absent"

audit_project="$tmp/audit-project"
mkdir -p "$audit_project/.limen/presets" "$audit_project/nested" "$tmp/audit-config/limen"
printf 'rw %s\n' "$audit_project/nested" > "$tmp/audit-config/limen/config"
printf 'ro %s\n' "$audit_project/nested" > "$audit_project/.limen/config"
printf 'rw %s\n' "$audit_project/nested" > "$audit_project/.limen/presets/audit"
audit_output="$(XDG_CONFIG_HOME="$tmp/audit-config" HOME="$home" \
  XDG_STATE_HOME="$xdg_state" XDG_DATA_HOME="$xdg_data" \
  "$LIMEN" --yes-project-config -n -C "$audit_project" -p audit \
  --home write --rw "$audit_project/nested" -- bash)"
assert_contains "$audit_output" "rw $audit_project/nested -> $audit_project/nested [global config $tmp/audit-config/limen/config]" 'global bind provenance survives duplicate paths'
assert_contains "$audit_output" "ro $audit_project/nested -> $audit_project/nested [project config $audit_project/.limen/config]" 'project bind provenance'
assert_contains "$audit_output" "rw $audit_project/nested -> $audit_project/nested [project preset $audit_project/.limen/presets/audit]" 'preset bind provenance survives duplicate paths'
assert_contains "$audit_output" "rw $audit_project/nested -> $audit_project/nested [CLI]" 'CLI bind provenance'
assert_contains "$audit_output" "Writable host paths:"$'\n'"  $home -> $home" 'writable HOME appears in writable path list'
assert_contains "$audit_output" "$audit_project/nested overrides earlier access within" 'nested mount overlap explained'
assert_contains "$audit_output" "$audit_project/nested covers earlier mount" 'duplicate mount replacement explained'
assert_contains "$audit_output" "$audit_project overrides earlier access within" 'project mount follows scratch mount'
assert_not_contains "$audit_output" '/tmp covers earlier mount' 'scratch mount does not shadow project mounts'
ancestor_output="$(run_limen --no-project-config -n -C "$audit_project" --ro "$tmp" --ro "$audit_project/nested" -- bash)"
assert_contains "$ancestor_output" "$audit_project overrides earlier access within" 'project overrides ancestor bind'
assert_contains "$ancestor_output" "ro $tmp -> $tmp [CLI]" 'ancestor bind retains provenance'
assert_contains "$ancestor_output" "$audit_project/nested overrides earlier access within" 'child restriction follows project'

root_overlap_output="$(run_limen --no-project-config -n -C "$audit_project" --rw / -- bash)"
assert_contains "$root_overlap_output" '/ covers earlier mount' 'explicit root bind overlap explained'

printf 'rw %s\n' "$tmp/unapproved-directory" > "$audit_project/.limen/config"
if run_limen_no_tty -C "$audit_project" -- bash >/dev/null 2>&1; then
  fail 'unapproved missing bind must be rejected'
fi
[[ ! -e "$tmp/unapproved-directory" ]] || fail 'unapproved config created directory'
ok 'unapproved config does not create directory'
if run_limen_no_tty --no-project-config -C "$audit_project" \
  --rw "$tmp/invalid-launch-directory" --ro-file "$tmp/nonexistent-file" -- bash >/dev/null 2>&1; then
  fail 'invalid file bind must be rejected'
fi
[[ ! -e "$tmp/invalid-launch-directory" ]] || fail 'invalid launch created directory'
ok 'invalid launch does not create pending directory'

fresh_output="$(HOME="$home" XDG_CONFIG_HOME="$tmp/fresh-config" \
  XDG_STATE_HOME="$tmp/fresh-state" XDG_DATA_HOME="$tmp/fresh-data" \
  "$LIMEN" --no-project-config -n -C "$audit_project" --persist .example \
  --rw "$tmp/fresh-bind" -- bash 2>&1)"
[[ ! -e "$tmp/fresh-state" && ! -e "$tmp/fresh-data" && ! -e "$tmp/fresh-bind" ]] || fail 'dry run created host state'
assert_contains "$fresh_output" 'would create bind directory:' 'fresh dry run reports creation without host state'

policy_project="$tmp/policy-project"
mkdir -p "$policy_project/.limen/presets"
for policy_source in config preset; do
  policy_args=()
  policy_file="$policy_project/.limen/config"
  if [[ "$policy_source" == "preset" ]]; then
    policy_file="$policy_project/.limen/presets/policy"
    policy_args=(-p policy)
    : > "$policy_project/.limen/config"
  fi
  for directive in \
    'home write' 'home read' 'real-ssh' 'profile local' 'profile external' \
    'cwd write' 'host-root read' 'host-root system' 'net on' 'agent-tools write' \
    'agent-tools read' 'agent-tools-dir ~' 'agent another-agent' \
    "path $path_a" \
    'env TEST_SETTING=secret' 'unset-env TEST_SETTING' 'dev-bind /dev/null'; do
    printf '%s\n' "$directive" > "$policy_file"
    for approval in prompt yes; do
      approval_args=()
      [[ "$approval" != "yes" ]] || approval_args=(--yes-project-config)
      if policy_output="$(run_limen_no_tty --dry-run -C "$policy_project" \
        "${policy_args[@]}" "${approval_args[@]}" -- bash 2>&1)"; then
        fail "$policy_source $directive requires dangerous approval ($approval)"
      fi
      assert_contains "$policy_output" 'dangerous .limen settings were not accepted' \
        "$policy_source $directive rejected ($approval)"
    done
    policy_output="$(run_limen_no_tty --dry-run -C "$policy_project" \
      "${policy_args[@]}" --allow-dangerous-project-config -- bash 2>&1)"
    assert_contains "$policy_output" 'Access-expanding settings (DANGEROUS):' \
      "$policy_source $directive explicitly approved and reported"
  done
  assert_contains "$policy_output" "dev-bind (rw device access) /dev/null -> /dev/null [project $policy_source $policy_file; DANGEROUS]" "$policy_source device provenance"
  for bad_directive in 'dev-bind' 'dev-bind /dev' 'dev-bind /dev/stdin' 'dev-bind /dev/limen-nonexistent-device'; do
    printf '%s\n' "$bad_directive" > "$policy_file"
    if policy_output="$(run_limen_no_tty --allow-dangerous-project-config -n -C "$policy_project" "${policy_args[@]}" -- bash 2>&1)"; then
      fail "$policy_source invalid device directive accepted"
    fi
    assert_contains "$policy_output" "$policy_file:1" "$policy_source invalid device has source line"
  done
  printf '%s\n' 'profile locked' 'home hidden' 'cwd read' 'host-root none' \
    'net off' 'agent-tools none' 'persist .safe' > "$policy_file"
  policy_output="$(run_limen_no_tty --dry-run -C "$policy_project" "${policy_args[@]}" -- bash 2>&1)"
  assert_contains "$policy_output" 'limen dry run' "$policy_source restrictive settings need no approval"
  assert_not_contains "$policy_output" 'DANGEROUS' "$policy_source restrictive settings not dangerous"
done

cli_policy_output="$(run_limen_no_tty --no-project-config --dry-run -C "$policy_project" --home write -- bash)"
assert_contains "$cli_policy_output" 'home: write' 'explicit CLI home access needs no project approval'
printf '%s\n' 'home write' > "$xdg_config/limen/config"
global_policy_output="$(run_limen_no_tty --no-project-config --dry-run -C "$policy_project" -- bash)"
assert_contains "$global_policy_output" 'home: write' 'trusted global home access needs no project approval'

printf 'dev-bind /dev/null\n' > "$xdg_config/limen/config"
printf 'dev-bind /dev/zero\n---\ntrue\n' > "$xdg_config/limen/presets/devices"
trusted_device_output="$(run_limen_no_tty --no-project-config -n -C "$project" -p devices)"
assert_contains "$trusted_device_output" "[global config $xdg_config/limen/config; DANGEROUS]" 'trusted global device requires no prompt'
assert_contains "$trusted_device_output" "[user preset $xdg_config/limen/presets/devices; DANGEROUS]" 'trusted user preset device requires no prompt'

bash "$ROOT/tests/review-regressions.sh"
printf 'all tests passed\n'
