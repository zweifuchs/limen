# limen

![Limen: a wizard containing a demon within a boundary](img/limen.jpg)

`limen` is a dependency-light Bash wrapper built on
[Bubblewrap](https://github.com/containers/bubblewrap). It lets coding agents
work freely inside one project without giving them writable access to the rest
of the machine.

Bubblewrap provides the lightweight Linux mount namespace that enforces the
filesystem boundary. Limen makes that boundary convenient to configure:
profiles, config, and presets define what the agent can see and change. The
project is writable by default, most of the host is read-only, the real HOME is
hidden, and the user's normal SSH keys are not exposed. Extra access must be
granted explicitly.

## The Main Use Case: Contain Autonomous Coding Agents

Limen is designed for running coding agents with broad autonomy inside the
workdir while placing the filesystem boundary outside the agent itself. For
example:

```sh
limen -p codex -- codex --dangerously-bypass-approvals-and-sandbox
limen -p pi -- pi
limen -p claude
```

For Claude Code, install and customize the
[`claude` example preset](examples/presets/claude) first. It exposes the native
installation, keeps Claude's configuration writable with HOME hidden, and
supports [the shared skills library](examples/skills/#share-skills-with-claude-code).

Here, Codex runs without its own approval prompts or sandbox, but it still
cannot write outside the project and other paths deliberately made writable by
Limen. The same boundary is useful for Pi and other agents that can execute
commands or modify files on your behalf.

The default `external` profile provides this starting point:

- the current project is writable;
- the rest of the host filesystem is read-only;
- the real HOME is hidden behind an empty temporary filesystem;
- agent state is kept separately from the real HOME;
- the user's real `~/.ssh` is not mounted; and
- network access remains enabled.

Profiles select useful baseline policies. Global config and presets customize
them for a machine or agent, while project-local config and presets add the
access needed by one particular project. Command-line options can override the
result for a single run.

Presets such as `codex` and `pi` hold reusable agent-specific settings. When a
project needs special access, create a [project-local Limen setup](#project-config):

```sh
limen init
```

Then put project policy in `.limen/config` and, when useful, agent-specific
overrides in `.limen/presets/codex` or `.limen/presets/pi`. For example, these
files can expose an extra reference directory read-only or allow writes to a
dedicated output directory. Inspect the complete resolved boundary before
launching an agent with:

```sh
limen -p codex --dry-run -- codex --dangerously-bypass-approvals-and-sandbox
```

This protects files through mount permissions; it is not a virtual machine or
a complete security boundary. The host outside HOME remains readable unless
`--host-root none` is selected, and network access remains available unless
`--no-net` is used. An empty host root does not contain the executable, dynamic
loader, libraries, or other system files; bind the runtime paths the command
needs, as shown under [Common Commands](#common-commands).

## What Limen Does

Limen starts a command in a lightweight Linux mount namespace. It uses the
host's installed programs and project files, so there is no container image to
build or separate development environment to maintain. Bubblewrap changes what
the process can see and which host paths it can modify.

The default policy keeps the current project writable, hides the real HOME,
and makes the rest of the host filesystem read-only. Additional directories or
individual files can be exposed explicitly as read-only or read-write. Limen
also separates agent state and SSH material from the user's normal files.

Before starting a command, `limen --dry-run` prints the resolved access plan.
This makes the sandbox policy inspectable instead of hiding it behind a large
command line.

The report includes writable HOME access, the ordered mounts, and the source
of each permission (defaults, environment, global config, project config,
preset, or CLI). Overlap notices identify later mounts that replace access
inside an earlier mount or cover it entirely. The grouped path lists show
requested mounts; consult mount order and overlap notices for exceptions.
Explicit directory binds on ancestors of the project mount run before the
project mount, so a read-only parent preserves the project’s configured access.
Binds targeting the project itself or its children still override that access.
For example, an explicit read-only child overrides a writable project.
Scratch mounts at `/tmp` and `/var/tmp` precede project and explicit mounts, so
projects and file grants beneath those paths remain accessible. Other host
contents under those scratch directories stay hidden unless granted explicitly.
Dry runs never create bind directories, persistent state, SSH files, or tools.

Limen is a process sandbox, not a virtual machine. It shares the host kernel,
does not filter system calls, and leaves network access enabled by default. The
default read-only host-root mount also allows broad read access outside the
hidden HOME. For a narrower boundary, use `--host-root none` with explicit
read-only runtime binds, and use `--no-net` when network access is unnecessary.
Commands run in a separate PID namespace, so they cannot see or signal host
processes through the sandbox's `/proc` and process IDs.

Read-only mounts do not prevent connections to filesystem Unix sockets.
`--no-net` isolates the network namespace, but a visible socket can still reach
a host service and request actions that service permits. The default host-root
mount can expose such sockets under `/run`. Use `--host-root system` to omit
host runtime directories, or `--host-root none` with explicit runtime binds;
also consider sockets in any directories you explicitly expose.

## Where Limen Helps

Limen is useful when a command needs normal development tools and focused
project access, but should not inherit the full authority of the interactive
user account. Typical situations include:

- running a coding agent that may execute shell commands in a repository;
- reviewing an unfamiliar project with the source tree read-only;
- sharing selected notes, documentation, or model files as read-only context;
- allowing generated output in one directory while protecting the rest of a
  project;
- keeping different tools or agent identities in separate state directories;
- using dedicated SSH keys instead of exposing the user's normal `~/.ssh`;
- running a task without network access; and
- inspecting the exact mount plan before a command is allowed to start.

Limen reduces accidental and over-broad access. It should not be treated as
protection against a hostile kernel exploit, and writable binds should be
granted with the same care as direct host access.

## Example Use Cases

Run a coding agent with the project writable and the real HOME hidden:

```sh
limen -- codex
```

Review a project without allowing source changes or network access:

```sh
limen --profile locked --no-net -- codex
```

Keep the project read-only but allow reports in one existing directory:

```sh
mkdir -p ./review-output
limen --cwd read --rw ./review-output -- codex
```

Give an agent one reference file without exposing its containing directory:

```sh
limen --ro-file ~/notes/project-context.md -- codex
```

Use isolated Codex state and a dedicated SSH directory:

```sh
limen \
  --persist .codex \
  --ssh-dir ~/.local/share/limen/ssh/work \
  -- codex
```

Audit the result without starting the agent:

```sh
limen --dry-run -- codex
```

## Default Policy

By default, `limen`:

- mounts the host filesystem read-only
- makes the current project writable
- hides the real home directory behind an empty tmpfs
- gives the sandbox a separate agent SSH directory at `~/.local/share/limen/ssh`
- stores per-command state under `~/.local/state/limen/<agent>`
- isolates process IDs and `/proc` from host processes
- replaces `/tmp` and `/var/tmp` with writable tmpfs scratch directories
- replaces the user runtime directory (`/run/user/UID`) with an empty private
  tmpfs, removes `DBUS_SESSION_BUS_ADDRESS`, and masks `/run/docker.sock`
- keeps network access enabled unless `--no-net` is used

## Runtime Directory And Desktop Services

The user runtime directory holds sockets to services that run outside the
sandbox. Reaching them bypasses the mount policy: the D-Bus session bus can ask
systemd to start a transient unit as your user (`systemd-run --user`), and
Podman or Docker sockets can start a container that mounts HOME. Membership in
the `docker` group makes `/run/docker.sock` root-equivalent.

Limen therefore hides the runtime directory behind an empty private tmpfs,
removes `DBUS_SESSION_BUS_ADDRESS`, and masks `/run/docker.sock` by default.
Grant only the services a command needs:

| Directive / option | Grants |
| --- | --- |
| `desktop` / `--desktop` | The low-risk bundle: the Wayland socket from `WAYLAND_DISPLAY`, filtered notifications, and audio. Services that are missing are skipped. |
| `notify` / `--notify` | Desktop notifications through `xdg-dbus-proxy`, filtered to `org.freedesktop.Notifications`. Other bus services, including systemd, stay unreachable. |
| `audio` / `--audio` | PipeWire (`pipewire-0`) and PulseAudio (`pulse/native`) sockets, including microphone capture. |
| `runtime-socket NAME` / `--runtime-socket NAME` | One existing socket or directory below `XDG_RUNTIME_DIR`, such as `wayland-1`. |
| `runtime-dir host` / `--runtime-dir host` | Legacy behavior of Limen 0.1.0 and earlier: the whole host runtime directory, `DBUS_SESSION_BUS_ADDRESS`, and the docker socket stay available. |

To keep GUI windows, notifications, and audio working everywhere, add one line
to the trusted global config `~/.config/limen/config`:

```text
desktop
```

Without it, an interactive start prints a short hint when it hid a session bus.
An explicit `runtime-dir private` silences that hint. Container engines,
keyrings, compositor and terminal IPC sockets (such as niri or Alacritty, which
can spawn host commands), and the unfiltered bus stay hidden even with
`desktop`; grant one deliberately per preset when needed, for example
`runtime-socket podman/podman.sock`.

Granting `runtime-socket bus` exposes the unfiltered session bus and undoes the
protection. With `--host-root system` or `none`, the runtime directory is not
mounted; the grants above still work. Project config and project presets need
dangerous approval for each of these settings.

## Requirements

For normal use, Limen requires:

- Linux with working mount, user, PID, IPC, and UTS namespaces. Bubblewrap must
  be allowed to create them; host or container restrictions can prevent this
  even when the executable is installed. `--no-net` also needs network
  namespace support;
- Bash 4.3 or newer, available as `bash` on `PATH`;
- [Bubblewrap](https://github.com/containers/bubblewrap) with
  [`--bind-fd` support](https://github.com/containers/bubblewrap/releases/tag/v0.10.0)
  (0.10.0 or newer, or a build with that feature backported), available as
  `bwrap` on `PATH`. The build must also support `--unshare-pid`, `--file`,
  `--perms`, and `--remount-ro` for process isolation and generated read-only
  SSH wrappers;
- GNU coreutils, including `realpath` with `-m` and `-s`, `readlink`, and
  `stat -c`, plus the standard file utilities; and
- an accessible host `/proc/self/fd`, used to open and validate state directories
  before handing their file descriptors to Bubblewrap.

It does not support macOS or Windows natively because Bubblewrap depends on
Linux namespaces.

The command you launch and its runtime must be installed and visible inside
the sandbox. SSH, SCP, SFTP, and Git over SSH additionally need the OpenSSH
client tools at `/usr/bin/ssh`, `/usr/bin/scp`, and `/usr/bin/sftp`, as applicable,
and `/bin/sh` for the wrappers. With `--host-root none`, expose the required
executables, loader, and libraries explicitly.

## Install

Install Bash, Bubblewrap, and coreutils first.

Fedora:

```sh
sudo dnf install bash bubblewrap coreutils
```

Debian or Ubuntu:

```sh
sudo apt install bash bubblewrap coreutils
```

Check the installed Bubblewrap build and namespace support:

```sh
bash --version
bwrap --version
bwrap --help | grep -F -- --bind-fd
bwrap --ro-bind / / --unshare-pid --unshare-ipc --unshare-uts --proc /proc -- /bin/true
```

The help check should print the `--bind-fd` option; the last command should exit
successfully. If the option is absent, upgrade Bubblewrap or install a build
with the feature backported. Namespace errors need to be resolved in the host
or outer container configuration. These checks do not prepare Limen state.

Then put `limen` somewhere on your `PATH`:

```sh
mkdir -p ~/.local/bin
install -m 755 limen ~/.local/bin/limen
```

Check that it runs:

```sh
limen --help
limen --version
```

`--help`, `--version`, and `--dry-run` do not launch Bubblewrap, so their success
alone does not establish that the runtime requirements are met.

## Current Fixes And Upgrade Notes

The unreleased fixes from 2026-11-06 address the sandbox review findings:

| Area | Current behavior |
| --- | --- |
| Commands | CLI command arguments survive configuration merging unchanged; preset and CLI commands cannot add Bubblewrap options. |
| State and persistence | Managed backing directories reject symlink components and are mounted through validated open descriptors. Dot-only agent names use `default`; persistence destinations are independent of hidden host HOME symlinks. |
| SSH | Generated wrappers are read-only and created only inside the sandbox. Existing SSH entries and permissions are preserved; real SSH mode accepts an absent optional config file. |
| Project approval | Directory grants containing HOME or sensitive credential/configuration paths require dangerous-project approval, including symlink aliases. |
| Processes | A separate PID namespace prevents commands from seeing or signalling host processes through process IDs. |
| Temporary directories | Projects and explicit file/directory grants under `/tmp` and `/var/tmp` remain accessible with their requested permissions. |

Two policy limits remain: visible filesystem Unix sockets outside the private
runtime directory can reach host services even on read-only mounts and with
`--no-net` (see [Runtime Directory And Desktop Services](#runtime-directory-and-desktop-services)), and a workspace alias
does not guarantee that the original project path is hidden. See
[What Limen Does](#what-limen-does) and [Workspace Alias](#workspace-alias).

When upgrading an existing setup:

- Check Bubblewrap's `--bind-fd` support before replacing the launcher.
- Managed state paths containing symlinks now fail with an error. Preserve any
  needed data and replace those links with real directories. To relocate the
  whole state store, configure `LIMEN_STATE_HOME` instead of linking individual
  managed subdirectories.
- Existing per-agent `bin` contents remain in place. Limen's generated SSH
  wrappers now live at `/dev/shm/limen/bin` and precede that directory on `PATH`.
  Existing SSH key permissions are no longer adjusted automatically; see [SSH](#ssh).
- Start new sessions to use the fixes. Already-running sessions retain their
  original mounts and process namespace.

See the [review resolutions](REVIEW-FINDINGS-2026-11-03.md#resolution-update--2026-11-06)
for all fourteen findings and their regression coverage, and the
[changelog](CHANGELOG.md) for the complete list of changes.

## Quick Start

Run an agent in the current project:

```sh
limen -- codex
```

Run a shell in the sandbox:

```sh
limen
```

Limen stops parsing options at the command name or an explicit `--`, preserving
all subsequent arguments. Use `--` after options accepting multiple paths
(`--ro`, `--rw`, `--path`, and similar) to mark where the command begins.
An explicit command, with or without `--`, overrides a preset's default command.

Give the sandbox one extra writable directory:

```sh
limen --rw ~/tmp -- codex
```

Give it one extra read-only directory:

```sh
limen --ro ~/notes -- codex
```

Add a directory to `PATH` without changing its filesystem access:

```sh
limen --path ~/tools/bin -- codex
```

Expose an external executable directory separately when HOME or the host root
hides it:

```sh
limen --ro ~/tools/bin --path ~/tools/bin -- codex
```

Hide a directory even though its parent is otherwise available:

```sh
limen --hide ~/notes/private -- codex
```

The hidden directory appears empty and read-only. File binds are applied after
hidden-directory mounts, so selected files can be exposed again:

```sh
limen --hide ~/notes/private \
  --ro-file ~/notes/private/context.md -- codex
```

Hiding is path-based. If the same host directory is reachable through another
path or an additional bind, hide that path separately when necessary.

Expose individual existing files without mounting their entire directories:

```sh
limen --ro-file ~/notes/context.md -- codex
limen --rw-file ./generated/result.json -- codex
```

File binds appear at the same paths inside the sandbox. A writable file bind
supports direct updates to the host file. Programs that save by renaming a
temporary file over the original may fail; give those programs a dedicated
writable directory with `--rw` instead.

Expose an individual device, for example the ALSA MIDI sequencer:

```sh
limen --dev-bind /dev/snd/seq -- aseqdump -l
```

`--dev-bind PATH` (or `dev-bind PATH` in config/presets) accepts one existing
character or block device under `/dev`. Repeat it for additional devices.
Paths must be canonical and absolute: symlinks in any component, `.`/`..`,
repeated or trailing slashes, and control characters are rejected. Directories,
regular files, FIFOs, sockets, and missing devices are rejected. Limen never
creates missing devices. Device directives are additive and use Bubblewrap
`--dev-bind PATH PATH` after the isolated `--dev /dev` mount. Dry-run shows
read-write device access, its source, and its position in the mount order.

Device access is dangerous: host permissions still apply, but this grants
read-write access and device operations, even when the application only reads
MIDI input. Project config and project presets require typing `allow` or
`--allow-dangerous-project-config`; `--yes-project-config` alone is insufficient.
Explicit CLI options, global config, and user presets follow the existing
trusted-source rules.

For a MIDI project, the minimal flat `.limen` file (or the addition
to an existing `.limen/config`) is:

```text
dev-bind /dev/snd/seq
```

Start from a host terminal with the updated Limen executable:

```sh
limen -C /path/to/music --allow-dangerous-project-config -- aseqdump -l
```

Then select the padKONTROL port reported by `aseqdump -l` with `aseqdump -p PORT`.
Add `dev-bind /dev/snd/timer` only if the application actually needs that device.
This setup does not expose audio-capture nodes or USB directories. The ALSA
sequencer is a shared interface, so it does not restrict access to one MIDI
controller. A program opening a raw MIDI node such as `/dev/snd/midiC3D0` must
instead use the sequencer API for this configuration.

Hardware-tested with a KORG padKONTROL: `aseqdump` received note-on, note-off,
and control-change events inside a nested Limen jail with only `/dev/snd/seq`
exposed; `/dev/snd/timer` was not needed.

An existing Limen jail cannot expose devices absent from its own `/dev`.
Restart the outer session from the host with the device directive to test real
hardware. Do not work around an outer sandbox's device restrictions.

Make the project read-only:

```sh
limen --cwd read -- codex
```

Disable network access:

```sh
limen --no-net -- codex
```

Do not expose the host filesystem root broadly:

```sh
limen --host-root none --ro /usr /bin /lib /lib64 -- codex
```

If an unrelated network mount is offline, use:

```bash
limen --host-root system -- codex
```

This mounts only `/usr`, `/etc`, `/bin`, `/sbin`, `/lib`, `/lib64`, and `/opt`
read-only where present, plus the usual project, HOME, state, SSH, and tool
mounts. It avoids recursively binding `/`, so mounts under `/mnt` or `/media`
are omitted. `--hide` cannot fix a failing root bind because it is applied
later. Additional runtime paths can be exposed with `--ro`. An unavailable
mount inside an included directory or an explicit bind can still cause a
failure. Set `host-root system` in config or a preset to keep this behavior.

`--host-root none` starts with an empty host root. It is not useful by itself:
the command can start only after its executable, dynamic loader, libraries,
and any other required runtime files are bound into the sandbox. The paths
above suit many conventional Linux installations, but distributions and
commands may require different paths. Use `--dry-run` to inspect the resulting
mount plan.

Print the sandbox access plan without starting it:

```sh
limen -n -- codex
```

Dry-run output includes real host paths, so treat it as diagnostic output
rather than anonymized output.

## Profiles

`limen` has three trust profiles.

`external` is the default. It hides the real home directory behind tmpfs, then
makes the explicit project, state, SSH, tool, and bind mounts available. Outside
HOME, the host filesystem remains broadly visible read-only unless you also
select `--host-root none`:

```sh
limen --profile external -- codex
```

`local` exposes the real home directory read-only. This is useful for local
model tools that benefit from broad read access. Writes still require explicit
writable binds:

```sh
limen --profile local -b ~/wiki ~/tmp -- my-local-agent
```

For an agent that can use both local and hosted models, give each mode its
own preset. Configure the local launcher to select only local providers.
Limen chooses permissions when it starts the process. Switching providers
in a running session keeps that process's file access. The Codex and Claude
example presets use `home hidden` and `host-root system` for hosted models.

`locked` hides the real home directory and makes the project read-only unless
you override it:

```sh
limen --profile locked -- some-command
limen --profile locked --cwd write -- some-command
```

## Home And State

Inside the sandbox, `HOME` still has the normal path, such as `/home/user`, but
the real home contents are hidden by default.

Persistent agent state is stored outside the sandbox:

```text
~/.config/limen/
  config
  presets/

~/.local/share/limen/
  ssh/
  tools/
    bin/

~/.local/state/limen/
  <agent>/
    bin/
    cache/
    config/
    share/
    home/
```

The agent name defaults to the command name:

```sh
limen -- codex
# state: ~/.local/state/limen/codex

limen -- hermes-agent
# state: ~/.local/state/limen/hermes-agent
```

Set it explicitly when needed:

```sh
limen --agent review-bot -- some-command
```

Some tools write to home dotdirs instead of XDG paths. Persist only those
specific paths with `--persist`:

```sh
limen --persist .codex -- codex
limen --persist .config/hermes-agent -- hermes-agent
```

That maps a sandbox path like `~/.config/hermes-agent` to:

```text
~/.local/state/limen/hermes-agent/home/.config/hermes-agent
```

When the selected agent name is `pi` and HOME is hidden, Limen persists `~/.pi`
automatically. Agent names default to the command basename and are sanitized
for use as state-directory names.

Limen adds its read-only SSH wrappers and per-agent `bin` directory near the
front of `PATH` and points `XDG_CACHE_HOME`, `XDG_CONFIG_HOME`, and
`XDG_DATA_HOME` at the agent's isolated state directories. The shared-tools
`bin` directory precedes both when shared tools are enabled. The per-agent
`bin` directory is optional and can hold your own executables; Limen no longer
creates it or populates it with wrappers.

State directories managed by Limen (the agent bucket, XDG directories, and
persistence backing paths) must be real directories, without symlink components
below the configured state root. Limen opens and validates these directories
before passing their descriptors to Bubblewrap; replacing a backing path during
startup cannot redirect that mount. Persistence destinations are normalized as
HOME-relative sandbox paths, independently of symlinks in the hidden host HOME.

Use `--home read` or `--home write` only when you intentionally want broader
home access:

```sh
limen --home read -- some-command
limen --home write -- some-command
```

## SSH

By default, the sandbox does not mount your real `~/.ssh`.

Instead, `~/.ssh` inside the sandbox is backed by:

```text
~/.local/share/limen/ssh
```

Shared or configured SSH directories are writable. Limen creates
`known_hosts` and a strict default SSH config when they are missing. Existing
files, symlinks, and directory permissions are left alone; imported private keys
should have mode `0600`. Generated `ssh`, `scp`, and `sftp` wrappers use that
config and live only in a read-only sandbox directory at `/dev/shm/limen/bin`.
Limen no longer writes wrappers into persistent agent state.

Use a separate SSH directory for a project or account:

```sh
limen --ssh-dir ~/.local/share/limen/ssh/work -- codex
```

Use your real host SSH directory only when that is deliberate:

```sh
limen --real-ssh -- codex
```

That mounts the real `~/.ssh` read-only. If its optional `config` file is absent,
the wrappers use `/dev/null` as an empty config. This mode does not prepare or
modify the unused shared SSH directory.

Limen does not clear an inherited `SSH_AUTH_SOCK`. Agent sockets in the
runtime directory (for example `/run/user/UID/ssh-agent.socket` or
`keyring/ssh`) are hidden by default; grant one deliberately with
`runtime-socket NAME`. A host SSH-agent socket elsewhere, for example under a
visible path outside `/tmp`, may still make identities loaded in that agent
available even while the real `~/.ssh` is hidden. Unset the variable when that
access is not wanted:

```sh
env -u SSH_AUTH_SOCK limen -- codex
```

## Config Syntax

Limen config and preset files use the same directive syntax:

```text
profile external
cwd write
host-root read
home hidden
net on
agent-tools read

ro ~/wiki
rw ./generated
path ~/tools/bin
env NODE_ENV=development
unset-env SSH_AUTH_SOCK
hide ~/wiki/private
ro-file ~/notes/context.md
rw-file ./generated/result.json
persist .codex
ssh-dir .limen/ssh
```

Blank lines and `#` comments are ignored. Inline comments are allowed:

```text
rw ./generated  # writable build output
```

Relative paths are resolved from the project directory. Paths starting with
`~/` are resolved from the real home directory. With `--find-config`, relative
paths in the discovered project config and project presets instead resolve
from the directory containing `.limen`. Global config, user presets, and CLI
paths retain their usual behavior.

Config and preset paths must be regular files rather than symlinks, and they
must not be group- or world-writable.

When an `ro` or `rw` bind source directory is missing, Limen warns and asks
whether to create it, ignore that bind, or stop. Creating it is the default.
Without a terminal, Limen automatically takes that default so automated runs
continue. Directory creation is deferred until project policy is approved and
the mount plan passes validation. During `--dry-run`, missing directories are
reported as planned creations without prompting to create them or changing
the filesystem; project-policy approval checks still apply.
Explicit `ro` and `rw` directory paths may be symlinks. Limen resolves the
complete chain and grants the same access at the configured path and at the
canonical target. When the project, HOME, or an explicit parent bind exposes
the host symlink, Limen follows it to a usable mount destination. If HOME hides
an intermediate path in the chain, Limen mounts the content there as well as
at the canonical target. When HOME hides the configured symlink itself, the
additional mount uses the configured path. Both paths refer to the same host files.

Startup prints these mappings, including the access mode and config source,
to stderr; dry runs include them in the report. For example, with
`~/wiki -> /mnt/data/wiki`, `rw ~/wiki` grants write access through both paths.
Targets of links inside that directory are not automatically granted access.
The automatic `~/.tools` mount retains its existing behavior; these rules
apply to explicitly configured directory binds.

Conflicting explicit directory modes for overlapping resolved targets are
rejected when a symlink is involved. Limen also rejects overlapping `hide`
directives and opposite-mode file exceptions inside a symlink target, since
otherwise one alias could bypass the restriction. Ordinary directory and file
exceptions without symlink binds retain their existing behavior. Sensitive
resolved targets in project config still require dangerous-config approval.
`ro-file` and `rw-file` sources must be existing regular files and cannot
themselves be symlinks.
For missing config or preset directory binds, the warning includes the source
file and line:

```text
limen: warning: bind directory is not available: /old/path (from /home/user/.config/limen/presets/pi:3)
```

Supported directives:

```text
profile MODE
cwd read|write
home hidden|read|write
host-root read|system|none
agent NAME
agent-tools read|write|none
agent-tools-dir DIR
net on|off
workspace
cwd-alias PATH
real-ssh
no-host-root

ro DIR
rw DIR
path DIR
env NAME=VALUE
unset-env NAME
hide DIR
ro-file FILE
rw-file FILE
dev-bind PATH
persist HOME_RELATIVE_PATH
ssh-dir DIR
```

Configuration is applied in this order:

```text
~/.config/limen/config
project config
selected preset
CLI options
```

Later layers override earlier scalar settings such as `profile`, `home`,
`host-root`, `agent-tools`, `ssh-dir`, and individual environment variables.
An `unset-env` directive participates in the same per-variable precedence as
`env`. Directory binds, hidden directories, file and device binds, PATH additions,
and persist directives are additive. `path` changes executable lookup only; use a
separate `ro` or `rw` directive when the directory also needs filesystem
access. PATH additions from later layers are searched first. Within one file
or command line, later additions are searched first. When the same normalized
sandbox path is added more than once, only its highest-precedence addition is
retained. Hidden directories
are applied after directory binds, and file binds are applied after hidden
directories. A file bind can therefore expose one file inside an otherwise
hidden directory. If the same file is listed both ways, read-only wins.

## Project Config

A project can define local `limen` config as either a single file:

```text
.limen
```

or an expanded directory:

```text
.limen/
  config
  presets/
    codex
```

By default, Limen looks only in the selected project directory (`-C DIR`,
`$PROJECT`, or the current directory). To find a setup from a subdirectory:

```sh
cd /repo/src/components
limen -f -p codex
# Long form: limen --find-config -p codex
```

`-f` / `--find-config` searches that directory and then its parents toward `/`.
The nearest `.limen` file or directory wins, including a directory containing
only presets. Ancestor setups are not merged. If no setup is found, Limen
reports an error. `--no-project-config` disables discovery, project config and
presets, and the automatic setup-root mount.

The command still starts in `/repo/src/components`, with its access controlled
by the profile and `--cwd`. If the setup is `/repo/.limen`, `/repo` is
automatically mounted read-only so the command can read surrounding project
context. Relative paths in that config and its project presets resolve from
`/repo`; for example, `ssh-dir .limen/ssh` selects `/repo/.limen/ssh`.
SSH selection and config approval rules remain unchanged.

Explicit binds override the automatic read-only mount. To make the whole
setup root writable, put this in `/repo/.limen/config`:

```text
rw .
```

More specific restrictions such as `ro ./secrets` still apply, and `--cwd read`
keeps the working subdirectory read-only even with a writable setup root.
When the setup is in the working directory itself, its existing access is
unchanged. Limen reports the selected setup at startup and includes the
automatic mount and its permission source in dry-run output. With `--workspace`
or `--cwd-alias`, a discovered parent remains available at its host path.

Create the expanded layout with:

```sh
limen init
```

If a flat `.limen` file already exists, `limen init` moves it to
`.limen/config`. It does not create `.limen/ssh`, so SSH behavior is unchanged.

Create project-local SSH explicitly with:

```sh
limen init --ssh
```

That creates `.limen/ssh/README.md` and `.limen/ssh/.gitignore`. Because
`limen init --ssh` also adds `ssh-dir .limen/ssh` to `.limen/config`, future
limen runs in that project use project-local SSH instead of the shared SSH
directory.

Before applying project-local `ro`, `rw`, `ro-file`, `rw-file`, or `ssh-dir`
directives from project config or a project preset, the wrapper prints the
resolved paths and asks for confirmation. Sensitive locations such as `/`,
`~`, `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.config/gh`, `~/.kube`, Limen
config/state/data directories, legacy Limen state, preset, tool, and SSH
directories under `~/.agents`, `/etc`, and `/usr/local/bin` are marked dangerous
and require typing `allow`. Directory grants containing a sensitive location
(for example `ro ~/.config` or a parent of HOME) require the same approval.
Ordinary HOME subdirectories such as `~/notes` still use ordinary approval.

A project preset's default command also needs ordinary approval, and the prompt
shows it. When a project preset overrides a user preset with the same name, the
prompt names the user preset it replaces. A command after `--` replaces the
preset command, so only the override notice is shown then.

Project config and project presets also require typing `allow` for settings
that can broaden access: `home read/write`, `profile local/external`,
`cwd write`, `host-root read/system`, `net on`, `real-ssh`, `agent-tools read/write`,
`agent-tools-dir`, `agent`, `runtime-dir host`, `desktop`, `notify`, `audio`, all
`runtime-socket` grants, all `dev-bind` device grants, all `path` additions,
and all `env`/`unset-env` changes. PATH additions are always dangerous because they
can shadow commands, including the command Limen launches. Environment changes
can alter executable and tool behavior. This includes selecting another agent's state
bucket or exposing a custom tools directory. These checks apply even if a
later setting or CLI option overrides the directive. `--yes-project-config`
does not approve these settings; use `--allow-dangerous-project-config` to
accept them non-interactively. Restrictive settings and `persist` do not by
themselves trigger a prompt. Global config, user presets, and explicit CLI
settings are trusted and do not require project-config approval.

The prompt explains each access-expanding setting in one line, for example that
`audio` includes microphone recording or that `runtime-dir host` lets the
sandbox start host processes. An interactive approval is remembered, so later
runs, including runs without a terminal, start with a one-line notice instead of
a prompt. The approval covers the file's exact bytes, the parsed directives
(including redacted `env` values), the resolved paths shown in the prompt, and
a project preset's command. Limen also binds approval to the selected preset,
agent, executable, working directory and sandbox permissions. Approving a
project for a local Pi run leaves the first Claude run subject to review.
Changing HOME access, adding a mount, or retargeting a bind asks again.
Approvals live in `~/.local/state/limen/.approvals` (under `LIMEN_STATE_HOME`).
Delete that directory to review every project again. The first run after
upgrading from unscoped approvals also asks for a fresh review.
Dry runs, `--yes-project-config`, and `--allow-dangerous-project-config` never
store an approval.

This makes a review workflow practical: an agent can write or extend `.limen`
with the [project setup skill](limen-project-setup/SKILL.md), and you confirm
the explained result once at the next start.

Useful flags:

```sh
limen --no-project-config -- codex
limen --yes-project-config -- codex
limen --allow-dangerous-project-config -- codex
```

This repository includes [.limen.example](.limen.example). The real
`.limen` file is ignored because it can contain local paths and SSH choices.

## Presets

Presets can be project-local or global:

```text
.limen/presets/NAME
~/.config/limen/presets/NAME
```

Project presets take precedence over global presets with the same name; Limen
shows that override in the project approval prompt. Presets
use directive syntax. A line containing only `---` separates limen directives
from the default command, which remains one argument per line.

Example:

```text
persist .codex
ro ~/wiki
---
codex
--model
gpt-5
```

Run it with:

```sh
limen -p codex
```

Arguments after the preset are added normally:

```sh
limen -p codex -b ~/tmp
```

A command after `--` overrides the preset command:

```sh
limen -p codex -- bash
```

Older argv-style preset files are no longer supported. For example, replace:

```text
--persist
.codex
```

with:

```text
persist .codex
```

## Examples

Copyable examples live in [examples](examples):

```text
examples/
  presets/
  project/
    .limen/
      config
      presets/
      ssh/  # optional; created by limen init --ssh
```

## Workspace Alias

Use `--workspace` to mount the project at `/workspace` inside the sandbox:

```sh
limen --workspace -- codex
```

Use `--cwd-alias` for another absolute path:

```sh
limen --cwd-alias /src -- codex
```

The alias must be an existing absolute host directory and cannot be `/`, a
location under HOME, `/dev`, `/proc`, `/sys`, `/tmp`, or `/var/tmp`.
Consequently, `--workspace` requires `/workspace` to exist on the host.

The alias changes the working path. The original host path can remain visible
through the default read-only host root, readable HOME, or explicit binds.
Aliasing does not hide that path or remove absolute paths already present in
project files, logs, git metadata, generated files, or dry-run output.

## Shared Tools

By default, Limen ensures that `~/.local/share/limen/tools/bin` exists, mounts
`~/.local/share/limen/tools` read-only, and adds its `bin` directory to `PATH`.
Use `--agent-tools-dir` to select another shared-tools directory. Limen also
mounts an existing `~/.tools` directory read-only for tools such as Node and
nodenv shims.

Allow a sandbox to modify shared tools:

```sh
limen --agent-tools write -- codex
```

Disable shared tools:

```sh
limen --agent-tools none -- codex
```

For executable directories already visible in the sandbox, add them directly:

```text
path ~/tools/bin
```

PATH does not grant filesystem access. Compose it with the ordinary access
directives for external directories:

```text
ro ~/tools/bin
path ~/tools/bin

rw ./project-tools/bin
path ./project-tools/bin
```

These explicit entries precede the shared-tools directory, Limen's read-only
SSH wrappers, the per-agent `bin` directory, and the inherited `PATH`. Multiple
entries use the configuration precedence rules described above. PATH entries
may be absent at startup, but cannot contain `:`.

## Environment

Environment variables are inherited by default. Config and presets can set or
remove individual variables inside the sandbox:

```text
env NODE_ENV=development
env TOOL_FLAGS=one two three
unset-env SSH_AUTH_SOCK
```

Values are literal: Limen does not perform shell evaluation or variable
expansion. Later configuration layers win per variable, and a later directive
within one layer wins. Dry-run reports whether a variable is set or unset and
where the directive came from, but redacts assigned values.

Limen-managed variables cannot be changed with `env` or `unset-env`: `HOME`,
`PATH`, `PWD`, `PROJECT`, `GIT_SSH_COMMAND`, `XDG_CACHE_HOME`,
`XDG_CONFIG_HOME`, and `XDG_DATA_HOME`. Use `path` to extend the sandbox
`PATH`, and use `ro` or `rw` separately if the directory needs to be exposed.

`limen` reads these environment variables:

```text
PROJECT             project directory if --project is not supplied
LIMEN_CONFIG_HOME  config directory, default ${XDG_CONFIG_HOME:-~/.config}/limen
LIMEN_STATE_HOME   state directory, default ${XDG_STATE_HOME:-~/.local/state}/limen
LIMEN_DATA_HOME    shared data directory, default ${XDG_DATA_HOME:-~/.local/share}/limen
AGENT_NAME          state bucket name if --agent is not supplied
AGENT_PROFILE       profile if --profile is not supplied
NET                 NET=0 disables network unless --net is passed
```

## Safety Notes

Use the default `external` profile for remote-backed tools. Bind only the
directories the tool should actually read or write.

Use `local` for local-model tools that need broader read access.

Avoid `--home write` unless you deliberately want the sandboxed command to have
full writable access to your real home directory.

Limen inherits the caller's environment. Environment variables containing API
keys, access tokens, passwords, socket paths, or other secrets remain visible
to the sandboxed command even when HOME is hidden. Remove variables that the
command does not need before starting Limen:

```sh
env -u OPENAI_API_KEY -u AWS_SECRET_ACCESS_KEY limen -- codex
```

For a tightly controlled environment, start with an empty one and add back the
variables required by Limen and the command. At minimum, provide `HOME` and a
usable `PATH`; add terminal and locale variables when needed:

```sh
env -i HOME="$HOME" PATH="$PATH" TERM="${TERM:-dumb}" limen -- codex
```

For the complete option reference:

```sh
limen --help
```

## Development

For the proposed addition of files and directories to running sessions, see
[Adding files and directories to running Limen sessions](LIVE-MOUNTS.md).
The design includes a successful local feasibility experiment; the feature is
not implemented yet.

Testing needs the runtime requirements above, `setsid` from util-linux, and
OpenSSH's `ssh` client for the SSH regressions. Install ShellCheck for static
analysis; the suite skips it when it is unavailable. Runtime tests create
temporary fixtures in the checkout and scratch directories, which must be
writable.

Run the test suite with:

```sh
tests/run-tests.sh
```

The suite runs Bash syntax checks, ShellCheck when installed, configuration and
dry-run checks, and real Bubblewrap runtime checks when namespaces are usable.
It also runs [review regressions](tests/review-regressions.sh) covering command
boundaries, approval checks, state manipulation across two launches, descriptor
pinning, SSH, PID isolation, and projects under scratch roots. Runtime checks
are reported as skipped when Bubblewrap cannot start; such a run does not
verify runtime isolation on that host.

The [practical test checklist](TEST-TODO.md) records the completed local smoke
tests and the remaining checks with everyday agent and SSH settings.

## Contact

alfred.eichenseher(AT)googlemail.com

## License

MIT License. See [LICENSE](LICENSE).
