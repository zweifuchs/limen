# limen

`limen` runs coding agents and other command-line harnesses inside a
[Bubblewrap](https://github.com/containers/bubblewrap) sandbox.

It is aimed at tools that should work in a project directory without getting
ambient access to your real home directory, host SSH keys, package-manager
state, and personal files.

By default, `limen`:

- mounts the host filesystem read-only
- makes the current project writable
- hides the real home directory behind an empty tmpfs
- gives the sandbox a separate agent SSH directory at `~/.local/share/limen/ssh`
- stores per-command state under `~/.local/state/limen/<agent>`
- replaces `/tmp` and `/var/tmp` with writable tmpfs scratch directories
- keeps network access enabled unless `--no-net` is used

## Install

Install Bubblewrap first.

Fedora:

```sh
sudo dnf install bubblewrap
```

Debian or Ubuntu:

```sh
sudo apt install bubblewrap
```

Then put `limen` somewhere on your `PATH`:

```sh
install -m 755 limen ~/.local/bin/limen
```

Check that it runs:

```sh
limen --help
```

## Quick Start

Run an agent in the current project:

```sh
limen -- codex
```

Run a shell in the sandbox:

```sh
limen
```

Give the sandbox one extra writable directory:

```sh
limen --rw ~/tmp -- codex
```

Give it one extra read-only directory:

```sh
limen --ro ~/notes -- codex
```

Expose individual existing files without mounting their entire directories:

```sh
limen --ro-file ~/notes/context.md -- codex
limen --rw-file ./generated/result.json -- codex
```

File binds appear at the same paths inside the sandbox. A writable file bind
supports direct updates to the host file. Programs that save by renaming a
temporary file over the original may fail; give those programs a dedicated
writable directory with `--rw` instead.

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

Limen adds its per-agent `bin` directory near the front of `PATH` and points
`XDG_CACHE_HOME`, `XDG_CONFIG_HOME`, and `XDG_DATA_HOME` at the agent's isolated
state directories. The shared-tools `bin` directory precedes the per-agent
directory when shared tools are enabled.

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
`known_hosts` and a strict default SSH config when they are missing, and its
per-agent `ssh`, `scp`, and `sftp` wrappers consistently use that config.

Use a separate SSH directory for a project or account:

```sh
limen --ssh-dir ~/.local/share/limen/ssh/work -- codex
```

Use your real host SSH directory only when that is deliberate:

```sh
limen --real-ssh -- codex
```

That mounts the real `~/.ssh` read-only.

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
`~/` are resolved from the real home directory.

Config and preset paths must be regular files rather than symlinks, and they
must not be group- or world-writable.

`ro` and `rw` bind source directories must already exist. `ro-file` and
`rw-file` sources must be existing regular files and cannot be symlinks. If a
bind path from a config or preset file is missing, the error includes the source
file and line:

```text
limen: preset bind source is not an available directory: /old/path (from /home/user/.config/limen/presets/pi:3)
```

Supported directives:

```text
profile MODE
cwd read|write
home hidden|read|write
host-root read|none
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
ro-file FILE
rw-file FILE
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
`host-root`, `agent-tools`, and `ssh-dir`. Directory binds, file binds, and
persist directives are additive. File binds are applied after directory binds,
so a file bind can narrow or widen access to that exact file inside a bound
directory. If the same file is listed both ways, read-only wins.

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
resolved paths and asks for confirmation. Project-local settings without any
of those directives do not trigger a prompt. Sensitive locations such as `/`,
`~`, `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.config/gh`, `~/.kube`, Limen
config/state/data directories, legacy Limen state, preset, tool, and SSH
directories under `~/.agents`, `/etc`, and `/usr/local/bin` are marked dangerous
and require typing `allow`.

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

Project presets take precedence over global presets with the same name. Presets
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

This reduces path exposure during normal command execution. It does not remove
absolute paths already present in project files, logs, git metadata, generated
files, or dry-run output.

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

## Environment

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

For the complete option reference:

```sh
limen --help
```

## Development

Run the test suite with:

```sh
tests/run-tests.sh
```

The suite runs Bash syntax checks, ShellCheck when installed, and dry-run
behavior checks for the main mount modes.

## License

MIT License. See [LICENSE](LICENSE).
