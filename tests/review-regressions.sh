#!/usr/bin/env bash
# shellcheck disable=SC2016 # Shell snippets expand variables inside the sandbox.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIMEN="$ROOT/limen"
fixture="$(mktemp -d "$ROOT/.limen-regressions.XXXXXX")"
host_pid=""
scratch_fixture=""
cleanup() {
  if [[ -n "$host_pid" ]]; then
    kill "$host_pid" 2>/dev/null || true
    wait "$host_pid" 2>/dev/null || true
  fi
  [[ -z "$scratch_fixture" ]] || rm -rf -- "$scratch_fixture"
  rm -rf -- "$fixture"
}
trap cleanup EXIT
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

printf -- '---\nsh\n-c\nexit 7\n' > "$fixture/project/.limen/presets/shadow"
printf -- '---\ntrue\n' > "$fixture/config/presets/shadow"
reject -n -p shadow
contains "$rejection" "default command: sh -c exit\\ 7" 'project preset command is shown'
contains "$rejection" "overrides user preset: $fixture/config/presets/shadow" 'project preset shadowing is shown'
contains "$rejection" '.limen binds were not accepted' 'project preset command requires approval'
output="$(run --yes-project-config -n -p shadow 2>&1)"
contains "$output" 'sh -c exit\ 7' 'approved project preset command runs'
rm "$fixture/config/presets/shadow"
reject -n -p shadow
contains "$rejection" '.limen binds were not accepted' 'command-only project preset requires approval'
output="$(run -n -p shadow -- true 2>&1 </dev/null)"
contains "$output" 'Command:' 'CLI command replaces unapproved project preset command'
rm "$fixture/project/.limen/presets/shadow"
ok 'project preset commands and user-preset shadowing require visible approval'

mkdir -m 700 "$fixture/runtime"
printf secret > "$fixture/runtime/secret"
for directive in desktop notify audio 'runtime-socket bus' 'runtime-dir host'; do
  printf '%s\n' "$directive" > "$fixture/project/.limen/config"
  XDG_RUNTIME_DIR="$fixture/runtime" reject --yes-project-config -n -- true
  contains "$rejection" 'dangerous .limen settings were not accepted' "$directive requires dangerous approval"
done
printf 'runtime-dir private\n' > "$fixture/project/.limen/config"
XDG_RUNTIME_DIR="$fixture/runtime" run --yes-project-config -n -- true >/dev/null 2>&1
printf 'ro %s\n' "$fixture/runtime" > "$fixture/project/.limen/config"
XDG_RUNTIME_DIR="$fixture/runtime" reject --yes-project-config -n -- true
contains "$rejection" 'dangerous .limen settings were not accepted' 'runtime directory bind requires dangerous approval'
rm "$fixture/project/.limen/config"
for name in ../x /abs a/../b ./x missing; do
  XDG_RUNTIME_DIR="$fixture/runtime" reject -n --runtime-socket "$name" -- true
  contains "$rejection" 'runtime-socket' "invalid runtime socket $name"
done
ok 'runtime socket grants require dangerous project approval and safe names'

printf 'runtime-dir host\naudio\n' > "$fixture/project/.limen/config"
reject -n -- true
contains "$rejection" 'Previous behavior: all session sockets become usable' 'runtime-dir host is explained'
contains "$rejection" 'microphone recording' 'audio is explained'
if command -v python3 >/dev/null 2>&1; then
  cat > "$fixture/pty-answer.py" <<'PY'
import os, pty, select, sys
pid, fd = pty.fork()
if pid == 0:
    os.execvp(sys.argv[2], sys.argv[2:])
out, sent = b"", False
while select.select([fd], [], [], 20)[0]:
    try:
        data = os.read(fd, 4096)
    except OSError:
        break
    if not data:
        break
    out += data
    if not sent and b"to continue" in out:
        os.write(fd, sys.argv[1].encode() + b"\n")
        sent = True
sys.exit(os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]))
PY
  answer() {
    env -u AGENT_NAME -u AGENT_PROFILE -u NET -u PROJECT \
      HOME="$fixture/home" LIMEN_CONFIG_HOME="$fixture/config" \
      LIMEN_STATE_HOME="$fixture/state" LIMEN_DATA_HOME="$fixture/data" \
      python3 -I "$fixture/pty-answer.py" "$1" "$LIMEN" -C "$fixture/project" "${@:2}" >/dev/null 2>&1
  }
  printf 'env TOKEN=one\n' > "$fixture/project/.limen/config"
  answer nope -n -- true && fail 'wrong approval answer accepted'
  answer allow -n -- true || fail 'interactive dry-run approval'
  reject -n -- true
  [[ ! -e "$fixture/state/.approvals" ]] || fail 'dry run or refusal stored an approval'
  if bwrap --ro-bind / / --unshare-pid -- /bin/true 2>/dev/null; then
    answer allow --yes-project-config --no-net -- true || fail 'interactive dangerous approval in yes mode'
    [[ ! -e "$fixture/state/.approvals" ]] || fail 'yes mode stored an approval'
    answer allow --no-net -- true || fail 'interactive approval run'
    [[ -d "$fixture/state/.approvals" ]] || fail 'approval was not remembered'
    output="$(run --no-net -- true 2>&1 </dev/null)" || fail 'remembered approval not reused'
    contains "$output" 'unchanged since approval' 'remembered approval is reported'
    mkdir -p "$fixture/home/.ssh"
    # Identical preset contents must still produce distinct approvals.
    printf 'profile local\n' > "$fixture/config/presets/pi"
    cp "$fixture/config/presets/pi" "$fixture/config/presets/claude"
    answer allow -p pi --no-net -- true || fail 'could not approve pi preset'
    output="$(run -p pi --no-net -- true 2>&1 </dev/null)" || fail 'pi approval not reused'
    contains "$output" 'unchanged since approval' 'pi approval is remembered'
    reject -p claude --no-net -- true
    contains "$rejection" 'dangerous .limen settings were not accepted' 'another preset needs its own approval'
    for changed in '--profile external' '--home hidden' '--host-root system' '--agent other' '--audio'; do
      read -r -a options <<< "$changed"
      reject -p pi --no-net "${options[@]}" -- true
      contains "$rejection" 'dangerous .limen settings were not accepted' "changed permission context: $changed"
    done
    printf 'ro %s\n' "$fixture/reference" >> "$fixture/config/presets/pi"
    reject -p pi --no-net -- true
    contains "$rejection" 'dangerous .limen settings were not accepted' 'additional preset grant needs new approval'
    rm "$fixture/config/presets/pi" "$fixture/config/presets/claude"
    printf 'env TOKEN=two\n' > "$fixture/project/.limen/config"
    reject --no-net -- true
    contains "$rejection" 'dangerous .limen settings were not accepted' 'changed redacted env value needs new approval'
  fi
  rm -rf -- "$fixture/state/.approvals"
fi
rm "$fixture/project/.limen/config"
ok 'project approvals explain settings and are remembered until the reviewed content changes'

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

  run --agent wrappers -- /bin/sh -ec '
    state="${XDG_CONFIG_HOME%/config}"
    mkdir -p "$state/bin"
    for name in ssh scp sftp; do ln -s "$HOME/private" "$state/bin/$name"; done
  '
  run --agent wrappers -- /bin/sh -ec '
    test "$(command -v ssh)" = /dev/shm/limen/bin/ssh
    ! touch /dev/shm/limen/bin/ssh 2>/dev/null
    ssh -G example.invalid >/dev/null 2>&1
  '
  [[ "$(cat "$fixture/home/private")" == private ]] || fail 'wrapper symlink changed private file'
  rm -r "$fixture/state/wrappers/bin"
  ln -s "$fixture/home" "$fixture/state/wrappers/bin"
  run --agent wrappers -- true
  [[ ! -e "$fixture/home/ssh" ]] || fail 'wrapper parent symlink followed'
  ok 'generated wrappers are read-only and never written through agent state links'

  run --agent persistence -- /bin/sh -ec '
    state="${XDG_CONFIG_HOME%/config}"
    ln -s "$HOME" "$state/home/saved"
  '
  reject --agent persistence --persist saved -- true
  contains "$rejection" 'must not contain symlinks' 'persistence source symlink'
  reject --agent persistence --persist saved/new-directory -- true
  [[ ! -e "$fixture/home/new-directory" ]] || fail 'persistence created directory outside state'
  run --agent pi -- /bin/sh -ec '
    state="${XDG_CONFIG_HOME%/config}"
    ln -s "$HOME" "$state/home/parent"
  '
  reject --agent pi --persist parent/new-directory -- true
  # Replace the automatic Pi backing directory between sessions.
  rmdir "$fixture/state/pi/home/.pi"
  ln -s "$fixture/home" "$fixture/state/pi/home/.pi"
  reject --agent pi -- true
  contains "$rejection" 'must not contain symlinks' 'automatic Pi persistence'
  ok 'persistence rejects escaped sources and parents across launches, including Pi'

  run --agent pinned --persist saved -- /bin/sh -ec 'printf original > "$HOME/saved/value"'
  mkdir "$fixture/hooks"
  cat > "$fixture/hooks/bwrap" <<'HOOK'
#!/usr/bin/env bash
set -euo pipefail
mv -- "$LIMEN_TEST_SWAP" "$LIMEN_TEST_SWAP.original"
ln -s -- "$LIMEN_TEST_PRIVATE" "$LIMEN_TEST_SWAP"
exec "$LIMEN_TEST_BWRAP" "$@"
HOOK
  chmod 755 "$fixture/hooks/bwrap"
  real_bwrap="$(command -v bwrap)"
  PATH="$fixture/hooks:$PATH" LIMEN_TEST_BWRAP="$real_bwrap" \
    LIMEN_TEST_SWAP="$fixture/state/pinned/home/saved" LIMEN_TEST_PRIVATE="$fixture/home" \
    run --agent pinned --persist saved -- /bin/sh -ec '
      test "$(cat "$HOME/saved/value")" = original
      printf pinned > "$HOME/saved/value"
    '
  [[ "$(cat "$fixture/state/pinned/home/saved.original/value")" == pinned ]] || fail 'backing directory was not pinned'
  [[ ! -e "$fixture/home/value" ]] || fail 'replacement symlink redirected persistence'
  ok 'replacing a persistence path just before Bubblewrap cannot redirect its open descriptor'

  ln -s actual "$fixture/home/requested"
  run --agent lexical --persist requested -- /bin/sh -ec '
    test -d "$HOME/requested"
    test ! -e "$HOME/actual"
    printf persisted > "$HOME/requested/value"
  '
  [[ "$(cat "$fixture/state/lexical/home/requested/value")" == persisted ]] || fail 'lexical persistence backing'
  reject --persist ../escape -- true
  ok 'persistence destinations are HOME-relative sandbox paths, independent of hidden host links'

  mkdir -p "$fixture/ssh/keys"
  chmod 700 "$fixture/ssh/keys"
  ln -s "$fixture/home/private" "$fixture/ssh/known_hosts"
  ln -s "$fixture/home/private" "$fixture/ssh/config"
  chmod 640 "$fixture/home/private"
  run --ssh-dir "$fixture/ssh" -- true
  [[ "$(stat -c %a "$fixture/ssh/keys")" == 700 ]] || fail 'SSH directory lost traversal permission'
  [[ "$(stat -c %a "$fixture/home/private")" == 640 ]] || fail 'SSH symlink target permissions changed'
  [[ "$(cat "$fixture/home/private")" == private ]] || fail 'SSH symlink target overwritten'
  ok 'SSH preparation preserves existing directories, files, and symlink targets'

  mkdir -p "$fixture/home/.ssh"
  run --real-ssh --ssh-dir "$fixture/unused-ssh" -- ssh -G example.invalid >/dev/null 2>&1
  run --real-ssh --ssh-dir "$fixture/unused-ssh" -- /bin/sh -ec '
    "$GIT_SSH_COMMAND" -G example.invalid >/dev/null 2>&1
  '
  [[ ! -e "$fixture/unused-ssh" ]] || fail 'real SSH mode prepared unused shared SSH'
  ok 'real SSH and Git work without an optional SSH config or unused shared directory'

  sleep 60 &
  host_pid=$!
  run --profile locked --no-net -- /bin/sh -ec '
    test ! -e "/proc/$1"
    ! kill -TERM "$1" 2>/dev/null
    sleep 0.01 &
    wait
  ' sh "$host_pid"
  kill -0 "$host_pid" || fail 'sandbox signalled host process'
  kill "$host_pid"
  wait "$host_pid" 2>/dev/null || true
  host_pid=""
  if run -- /bin/sh -c 'exit 42'; then fail 'exit status lost'; else [[ $? == 42 ]] || fail 'exit status changed'; fi
  if run -- /bin/sh -c 'kill -TERM $$'; then fail 'signal status lost'; else [[ $? == 143 ]] || fail 'signal status changed'; fi
  ok 'PID isolation protects host processes and preserves child and signal exit status'

  for scratch_root in /tmp /var/tmp; do
    scratch_fixture="$(mktemp -d "$scratch_root/limen-regressions.XXXXXX")"
    mkdir -p "$scratch_fixture/project/restricted" "$scratch_fixture/reference"
    printf secret > "$scratch_fixture/hidden-sibling"
    printf reference > "$scratch_fixture/reference/file"
    run -C "$scratch_fixture/project" --ro "$scratch_fixture/project/restricted" \
      --ro-file "$scratch_fixture/reference/file" -- /bin/sh -ec '
        touch ./writable
        ! touch ./restricted/denied 2>/dev/null
        test "$(cat "$1/reference/file")" = reference
        test ! -e "$1/hidden-sibling"
      ' sh "$scratch_fixture"
    [[ -f "$scratch_fixture/project/writable" ]] || fail 'scratch project write lost'
    run -C "$scratch_fixture/project" --cwd read --rw "$scratch_fixture/project/restricted" -- /bin/sh -ec '
      ! touch ./denied 2>/dev/null
      touch ./restricted/allowed
    '
    rm -rf -- "$scratch_fixture"
    scratch_fixture=""
  done
  run --ro /tmp -- /bin/sh -ec 'ssh -G example.invalid >/dev/null 2>&1'
  run --host-root system -- /bin/sh -ec 'test ! -e /run'
  ok 'scratch projects and explicit file grants work with read/write restrictions intact'

  XDG_RUNTIME_DIR="$fixture/runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$fixture/runtime/bus" \
    run -- /bin/sh -ec 'test ! -e "$1/secret"; test -z "${DBUS_SESSION_BUS_ADDRESS:-}"' sh "$fixture/runtime"
  XDG_RUNTIME_DIR="$fixture/runtime" run --host-root system -- /bin/sh -ec 'test ! -e "$1/secret"' sh "$fixture/runtime"
  XDG_RUNTIME_DIR="$fixture/runtime" DBUS_SESSION_BUS_ADDRESS=kept \
    run --runtime-dir host -- /bin/sh -ec 'test -e "$1/secret"; test "$DBUS_SESSION_BUS_ADDRESS" = kept' sh "$fixture/runtime"
  if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$fixture/runtime/granted"
    XDG_RUNTIME_DIR="$fixture/runtime" run --runtime-socket granted -- \
      /bin/sh -ec 'test -S "$1/granted"; test ! -e "$1/secret"' sh "$fixture/runtime"
  fi
  if [[ -S /run/docker.sock ]]; then
    run -- /bin/sh -ec 'test -c /run/docker.sock'
  fi
  XDG_RUNTIME_DIR="$fixture/runtime" WAYLAND_DISPLAY=missing \
    run --desktop -- /bin/sh -ec 'test ! -e "$1/secret"' sh "$fixture/runtime" 2>/dev/null
  ok 'runtime directory is private by default and selected sockets can be granted'
else
  ok 'command boundary runtime regressions skipped (Bubblewrap unavailable)'
fi
