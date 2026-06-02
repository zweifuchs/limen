# abwrap

`abwrap` runs agent harnesses inside a Bubblewrap sandbox.

The default is aimed at external-model agents: keep the real home directory
hidden, expose only explicit work directories, use shared agent-only SSH keys,
and keep per-harness state under one uncluttered directory.

Run:

```sh
./abwrap --help
```

for the complete option reference.

## Presets

Use `-p NAME` or `--preset NAME` to load wrapper arguments and an optional
default command from:

```text
~/.agents/presets/NAME
```

Preset files use one argument per line. Blank lines are ignored, lines
beginning with `#` are comments, and inline comments after `#` are stripped.
Shell quoting is not interpreted; one line equals one argv argument. A leading
`~/` at the beginning of an argument is expanded to `$HOME/`.

A line containing exactly `---` separates wrapper arguments from the default
command. Lines before `---` are injected before user-supplied wrapper
arguments. Lines after `---` are the preset default command. If the user passes
a command after `--`, that command overrides the preset command.

Example `~/.agents/presets/agy`:

```text
# ~/.agents/presets/agy
-r
~/.local/bin
--persist
.gemini
--persist
.antigravitycli
---
agy
```

Example `~/.agents/presets/pi`:

```text
# ~/.agents/presets/pi
--profile
local
-b
~/tmp
~/wiki
~/agents/pmanager
~/.pi
---
pi
```

Example `~/.agents/presets/codex`:

```text
# ~/.agents/presets/codex
--persist
.codex
---
codex
```

Example `~/.agents/presets/hermes`:

```text
# ~/.agents/presets/hermes
--profile
local
--persist
.hermes
---
hermes
```

Common preset runs:

```sh
./abwrap -p agy
./abwrap -p pi -b ~/extra
./abwrap -p pi -- bash
```

## Dry Run

Use `--dry-run` to print the final `bwrap` command without starting the
sandbox:

```sh
./abwrap --dry-run -- codex
./abwrap -p pi --dry-run
./abwrap --yes-project-config --dry-run -- codex
```

This is useful for checking profiles, presets, `.abwrap` binds, environment
variables, and mount order. Dry runs still validate referenced directories, but
do not create or update agent state. With `--workspace` or `--cwd-alias`, dry
runs still show the real host source path because they print the actual
host-side `bwrap` command.

## Default Shape

By default:

- the host filesystem is mounted read-only
- the current project directory is writable
- `HOME` remains the real path, for example `/home/alf`
- the real home directory is hidden behind an empty tmpfs
- network is enabled
- `~/.ssh` inside the sandbox is backed by shared agent SSH at `~/.agents/ssh`
- `--ssh-dir DIR` can select a different agent SSH directory for `~/.ssh`
- `~/.tools` is mounted read-only when present
- `~/.agents/tools` is mounted read-only
- `~/.agents/tools/bin` is added to `PATH`
- per-harness XDG state is stored under `~/.agents/state/<agent>`

Outside the sandbox:

```text
~/.agents/
  ssh/
  tools/
    bin/
  state/
    <agent>/
      bin/
      cache/
      config/
      share/
      home/
```

Inside the sandbox:

```text
HOME=/home/alf
~/.ssh -> ~/.agents/ssh, or the selected --ssh-dir
XDG_CACHE_HOME=~/.agents/state/<agent>/cache
XDG_CONFIG_HOME=~/.agents/state/<agent>/config
XDG_DATA_HOME=~/.agents/state/<agent>/share
PATH includes ~/.agents/state/<agent>/bin and ~/.agents/tools/bin
GIT_SSH_COMMAND=ssh -F ~/.ssh/config
```

The agent name defaults to the first command name:

```sh
./abwrap -- codex
# state: ~/.agents/state/codex

./abwrap -- hermes-agent
# state: ~/.agents/state/hermes-agent
```

With no command, `bash` is started and the state bucket is `default`.

Override the agent name explicitly:

```sh
./abwrap --agent my-agent -- some-command
# state: ~/.agents/state/my-agent
```

## Profiles

`external` is the default:

```sh
./abwrap --profile external -- codex
```

It hides the real home directory. Use this for remote-backed harnesses unless
there is a specific reason to expose more.

`local` exposes the real home directory read-only:

```sh
./abwrap --profile local -b ~/{wiki,coach} -- pi
./abwrap --profile local -b ~/{wiki,coach} -- hermes-agent
```

This is useful for local-model harnesses that benefit from broad read access.
Writes still require explicit writable binds such as `-b`.

`locked` hides the real home directory and makes the project/CWD read-only
unless `--cwd write` is also passed. `/tmp` and `/var/tmp` remain writable
tmpfs scratch and are discarded when the sandbox exits:

```sh
./abwrap --profile locked -- some-command
./abwrap --profile locked --cwd write -- some-command
```

Use an explicit bind for durable scratch:

```sh
./abwrap --profile locked -b ~/tmp -- some-command
```

## Home Override

Use `--home MODE` to override the profile's default HOME behavior:

```sh
./abwrap --home hidden -- codex
./abwrap --home read -- codex
./abwrap --home write -- codex
```

Modes:

- `hidden` — Hide real HOME with an empty tmpfs overlay. Only explicit binds appear.
- `read` — Real HOME is visible read-only. Writable exceptions via `-b`.
- `write` — Real HOME is visible writable. Deliberate full-home write access.

## Work Directory Access

The current project directory is writable by default:

```sh
./abwrap -- codex
```

Make it read-only:

```sh
./abwrap --cwd read -- codex
```

Add writable directories:

```sh
./abwrap -b ~/{wiki,coach} -- codex
```

Add read-only directories:

```sh
./abwrap -r ~/notes -- codex
```

Brace expansion is done by the shell before `abwrap` receives the arguments, so
commands like `-b ~/{wiki,coach}` work as expected.

Hide the host project path from normal sandbox path lookups:

```sh
./abwrap --workspace -- codex
./abwrap --cwd-alias /src -- codex
```

`--workspace` mounts the project at `/workspace` inside the sandbox.
`--cwd-alias PATH` mounts it at a custom absolute path. The alias path must
already exist as a host directory. The wrapper starts the command there and
sets `PWD` and `PROJECT` to the sandbox-visible path.

This is path minimization, not project anonymization. The agent can still read
project contents, git remotes, package metadata, logs, generated files, and any
absolute paths already stored in files or emitted by tools.

## Project Config

If the project directory contains a `.abwrap` file, `abwrap` loads additional
read-only and read-write binds, plus an optional project SSH directory, before
starting the sandbox.

The file format is one bind per line:

```text
# .abwrap
ro ~/wiki
ro ~/notes
rw ./generated
rw ~/tmp
ssh-dir ~/.agents/ssh/my-project
```

Blank lines are ignored, and `#` starts a comment. Paths beginning with `~/`
are resolved under the real home directory. Relative paths are resolved from
the project directory, even when `abwrap -C DIR` is run from another location.

Before applying the settings, `abwrap` prints the resolved paths and asks for
confirmation:

```text
.abwrap found in /home/alf/project

SSH directory:
  /home/alf/.agents/ssh/my-project

Read-only binds:
  /home/alf/wiki

Read-write binds:
  /home/alf/project/generated

Press Enter to continue, or Ctrl-C to abort.
```

Sensitive locations such as `/`, `~`, `~/.ssh`, `~/.gnupg`, `~/.aws`,
`~/.config/gh`, `~/.kube`, `~/.agents`, `/etc`, and `/usr/local/bin` are still
allowed, but they are marked dangerous and require a typed acknowledgement:

```text
Type "allow" to continue, or Ctrl-C to abort.
```

Useful project-config options:

```sh
./abwrap --no-project-config -- codex
./abwrap --yes-project-config -- codex
./abwrap --allow-dangerous-project-config -- codex
```

`ssh-dir` entries under `~/.agents/ssh` are treated as non-dangerous. SSH
directories elsewhere, including `~/.ssh`, are dangerous because they can expose
host credentials.

`--yes-project-config` accepts non-dangerous `.abwrap` settings without
prompting. `--allow-dangerous-project-config` accepts all `.abwrap` settings
without prompting.

## Persistent Home Paths

Some tools write directly into home dotdirs instead of respecting XDG paths.
Use `--persist` for those specific paths without exposing the rest of home:

```sh
./abwrap --persist .codex -- codex
./abwrap --persist .config/hermes-agent -- hermes-agent
```

Example mapping:

```text
inside:  ~/.config/hermes-agent
outside: ~/.agents/state/hermes-agent/home/.config/hermes-agent
```

The `pi` agent automatically persists `~/.pi` when HOME is hidden:

```text
inside:  ~/.pi
outside: ~/.agents/state/pi/home/.pi
```

With `--profile local` or `--home read`, the real `~/.pi` is visible
read-only instead.

## Agent SSH

By default, the sandbox does not expose the real `~/.ssh`.

Instead:

```text
inside:  ~/.ssh
outside: ~/.agents/ssh
```

Use `--ssh-dir` to select a separate agent SSH directory:

```sh
./abwrap --ssh-dir ~/.agents/ssh/work -- codex
```

That mounts the selected directory as `~/.ssh` inside the sandbox. Each SSH
directory can carry its own `config`, keys, and `known_hosts`.

On first use, if `~/.agents/ssh` is empty and `~/.pi/ssh` exists, `abwrap`
copies the existing agent SSH material from `~/.pi/ssh` into `~/.agents/ssh`.

If `~/.agents/ssh/config` does not exist, `abwrap` creates one with entries
for `agent_ed25519` and `pi_agent_ed25519` keys.

Custom `--ssh-dir` directories are created when needed and get the same default
config if they do not already have one. The old `~/.pi/ssh` migration only
applies to the default `~/.agents/ssh` directory.

Use real host SSH only when intentional:

```sh
./abwrap --real-ssh -- codex
```

That mounts the real `~/.ssh` read-only.

## Agent Tools

Shared agent tools live at:

```text
~/.agents/tools
~/.agents/tools/bin
```

Default mode is read-only:

```sh
./abwrap -- codex
```

Allow a harness to modify shared tools:

```sh
./abwrap --agent-tools write -- codex
```

Disable the shared tools mount:

```sh
./abwrap --agent-tools none -- codex
```

Override the tools directory:

```sh
./abwrap --agent-tools-dir ~/some/tools -- codex
```

## Common Commands

Named preset for Antigravity:

```sh
./abwrap -p agy
```

Named preset for Pi with an extra writable bind:

```sh
./abwrap -p pi -b ~/extra
```

Named preset for Pi while overriding the preset command:

```sh
./abwrap -p pi -- bash
```

External Codex with only `~/tmp` writable and isolated Codex home state:

```sh
./abwrap -b ~/tmp --persist .codex -- codex --dangerously-bypass-approvals-and-sandbox
```

External Codex with the real `~/.codex` writable, matching the older pattern:

```sh
./abwrap --home hidden -b ~/{tmp,.codex} -- codex --dangerously-bypass-approvals-and-sandbox
```

Local Pi with broad read access and selected writable work areas:

```sh
./abwrap --profile local -b ~/{wiki,coach} -- pi
```

Hermes using a local model:

```sh
./abwrap --profile local -b ~/{wiki,coach} --persist .config/hermes-agent -- hermes-agent
```

External Codex with the project visible as `/workspace`:

```sh
./abwrap --workspace -- codex
```

Network-disabled run:

```sh
./abwrap --no-net -- pi
```

## Environment

Useful environment variables:

```text
PROJECT        project directory if --project is not supplied
AGENTS_HOME    top-level agent state directory, default ~/.agents
AGENT_NAME     state bucket name if --agent is not supplied
AGENT_PROFILE  profile if --profile is not supplied
NET            NET=0 disables network unless --net is passed
PI_HOME        fallback source for first-run SSH migration, default ~/.pi
```

## Safety Notes

Use `--profile external` or the default for remote-backed agents. Bind only the
directories that the harness should read or write.

Use `--profile local` for local-model harnesses that need broad read access.
This still keeps writes narrow unless you pass `--home write` or explicit
writable binds.

Avoid `--home write` unless you deliberately want full writable access to your
real home.
