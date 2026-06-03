# abwrap

`abwrap` runs coding agents and other command-line harnesses inside a
[Bubblewrap](https://github.com/containers/bubblewrap) sandbox.

It is aimed at tools that should work in a project directory without getting
ambient access to your real home directory, host SSH keys, package-manager
state, and personal files.

By default, `abwrap`:

- mounts the host filesystem read-only
- makes the current project writable
- hides the real home directory behind an empty tmpfs
- gives the sandbox a separate agent SSH directory at `~/.local/share/abwrap/ssh`
- stores per-command state under `~/.local/state/abwrap/<agent>`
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

Then put `abwrap` somewhere on your `PATH`:

```sh
install -m 755 abwrap ~/.local/bin/abwrap
```

Check that it runs:

```sh
abwrap --help
```

## Quick Start

Run an agent in the current project:

```sh
abwrap -- codex
```

Run a shell in the sandbox:

```sh
abwrap
```

Give the sandbox one extra writable directory:

```sh
abwrap -b ~/tmp -- codex
```

Give it one extra read-only directory:

```sh
abwrap -r ~/notes -- codex
```

Make the project read-only:

```sh
abwrap --cwd read -- codex
```

Disable network access:

```sh
abwrap --no-net -- codex
```

Print the `bwrap` command without starting the sandbox:

```sh
abwrap -n -- codex
```

Dry-run output includes real host paths and the inherited `PATH`, so treat it
as diagnostic output rather than anonymized output.

## Profiles

`abwrap` has three trust profiles.

`external` is the default. It hides the real home directory and only exposes
explicit project, state, SSH, tool, and bind paths:

```sh
abwrap --profile external -- codex
```

`local` exposes the real home directory read-only. This is useful for local
model tools that benefit from broad read access. Writes still require explicit
writable binds:

```sh
abwrap --profile local -b ~/wiki ~/tmp -- my-local-agent
```

`locked` hides the real home directory and makes the project read-only unless
you override it:

```sh
abwrap --profile locked -- some-command
abwrap --profile locked --cwd write -- some-command
```

## Home And State

Inside the sandbox, `HOME` still has the normal path, such as `/home/user`, but
the real home contents are hidden by default.

Persistent agent state is stored outside the sandbox:

```text
~/.config/abwrap/
  presets/

~/.local/share/abwrap/
  ssh/
  tools/
    bin/

~/.local/state/abwrap/
  <agent>/
    bin/
    cache/
    config/
    share/
    home/
```

The agent name defaults to the command name:

```sh
abwrap -- codex
# state: ~/.local/state/abwrap/codex

abwrap -- hermes-agent
# state: ~/.local/state/abwrap/hermes-agent
```

Set it explicitly when needed:

```sh
abwrap --agent review-bot -- some-command
```

Some tools write to home dotdirs instead of XDG paths. Persist only those
specific paths with `--persist`:

```sh
abwrap --persist .codex -- codex
abwrap --persist .config/hermes-agent -- hermes-agent
```

That maps a sandbox path like `~/.config/hermes-agent` to:

```text
~/.local/state/abwrap/hermes-agent/home/.config/hermes-agent
```

Use `--home read` or `--home write` only when you intentionally want broader
home access:

```sh
abwrap --home read -- some-command
abwrap --home write -- some-command
```

## SSH

By default, the sandbox does not mount your real `~/.ssh`.

Instead, `~/.ssh` inside the sandbox is backed by:

```text
~/.local/share/abwrap/ssh
```

Use a separate SSH directory for a project or account:

```sh
abwrap --ssh-dir ~/.local/share/abwrap/ssh/work -- codex
```

Use your real host SSH directory only when that is deliberate:

```sh
abwrap --real-ssh -- codex
```

That mounts the real `~/.ssh` read-only.

## Project Config

A project can define local `abwrap` binds in `.abwrap`:

```text
ro ~/wiki
rw ./generated
rw ~/tmp
ssh-dir ~/.local/share/abwrap/ssh/my-project
```

Relative paths are resolved from the project directory. Paths starting with
`~/` are resolved from the real home directory.

Before applying `.abwrap`, the wrapper prints the resolved paths and asks for
confirmation. Sensitive locations such as `/`, `~`, `~/.ssh`, `~/.gnupg`,
`~/.aws`, `~/.config/gh`, `~/.kube`, abwrap config/state/data directories,
legacy `~/.agents`, `/etc`, and `/usr/local/bin` are marked dangerous and
require typing `allow`.

Useful flags:

```sh
abwrap --no-project-config -- codex
abwrap --yes-project-config -- codex
abwrap --allow-dangerous-project-config -- codex
```

This repository includes [.abwrap.example](.abwrap.example). The real
`.abwrap` file is ignored because it can contain local paths and SSH choices.

## Presets

Presets live in:

```text
~/.config/abwrap/presets/NAME
```

For compatibility, presets in `~/.agents/presets/NAME` are still found when no
new preset with the same name exists.

Use one argument per line. A line containing only `---` separates wrapper
arguments from the default command.

Example:

```text
--persist
.codex
---
codex
```

Run it with:

```sh
abwrap -p codex
```

Arguments after the preset are added normally:

```sh
abwrap -p codex -b ~/tmp
```

A command after `--` overrides the preset command:

```sh
abwrap -p codex -- bash
```

## Workspace Alias

Use `--workspace` to mount the project at `/workspace` inside the sandbox:

```sh
abwrap --workspace -- codex
```

Use `--cwd-alias` for another absolute path:

```sh
abwrap --cwd-alias /src -- codex
```

This reduces path exposure during normal command execution. It does not remove
absolute paths already present in project files, logs, git metadata, generated
files, or dry-run output.

## Shared Tools

If present, `~/.local/share/abwrap/tools` is mounted read-only and
`~/.local/share/abwrap/tools/bin` is added to `PATH`.

Allow a sandbox to modify shared tools:

```sh
abwrap --agent-tools write -- codex
```

Disable shared tools:

```sh
abwrap --agent-tools none -- codex
```

## Environment

`abwrap` reads these environment variables:

```text
PROJECT             project directory if --project is not supplied
ABWRAP_CONFIG_HOME  config directory, default ${XDG_CONFIG_HOME:-~/.config}/abwrap
ABWRAP_STATE_HOME   state directory, default ${XDG_STATE_HOME:-~/.local/state}/abwrap
ABWRAP_DATA_HOME    shared data directory, default ${XDG_DATA_HOME:-~/.local/share}/abwrap
AGENTS_HOME         legacy top-level layout override
AGENT_NAME          state bucket name if --agent is not supplied
AGENT_PROFILE       profile if --profile is not supplied
NET                 NET=0 disables network unless --net is passed
PI_HOME             fallback source for first-run SSH migration, default ~/.pi
```

## Safety Notes

Use the default `external` profile for remote-backed tools. Bind only the
directories the tool should actually read or write.

Use `local` for local-model tools that need broader read access.

Avoid `--home write` unless you deliberately want the sandboxed command to have
full writable access to your real home directory.

For the complete option reference:

```sh
abwrap --help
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
