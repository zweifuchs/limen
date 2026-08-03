# Limen

Limen runs coding agents and other command-line programs inside a
[Bubblewrap](https://github.com/containers/bubblewrap) sandbox. It is useful
when a tool needs to work on one project without receiving unrestricted access
to the rest of your home directory.

By default, Limen:

- makes the current project writable;
- hides the contents of the real HOME directory;
- leaves the rest of the host filesystem broadly visible read-only;
- gives each agent isolated state under `~/.local/state/limen/`;
- uses separate agent SSH files from `~/.local/share/limen/ssh`;
- provides private writable `/tmp` and `/var/tmp` directories; and
- leaves network access enabled.

## Important: HOME access

Inside the sandbox, `$HOME` keeps its normal path. For example, if the host
user's home is `/home/alice`, then the sandbox also has:

```sh
HOME=/home/alice
```

The path stays the same, but what is mounted there depends on the selected
profile or `--home` mode:

| Setting | Can read the real host HOME? | Can write the real host HOME? | What writes persist? |
| --- | --- | --- | --- |
| `external` / `--home hidden` | No | No | Only explicitly persistent or read-write mounts |
| `locked` / `--home hidden` | No | No | Only explicitly persistent or read-write mounts |
| `local` / `--home read` | Yes | No, except explicit read-write mounts | Writes to explicit persistent or read-write mounts |
| `--home write` | Yes | Yes | All HOME writes affect the host |

With hidden HOME, Limen places an empty writable tmpfs at the user's normal
HOME path. Programs can create ordinary files there, but those files disappear
when the sandbox exits. The real files that were already in the user's HOME
are neither readable nor writable through that overlay.

Limen then mounts selected paths into the hidden HOME. These exceptions include:

- the current project, if its host path is under HOME;
- per-agent state under `~/.local/state/limen/<agent>`;
- the selected SSH directory, mounted inside the sandbox as `~/.ssh`;
- shared tools under `~/.local/share/limen/tools`;
- paths selected with `--persist`; and
- directories explicitly added with `--ro` or `--rw`; and
- files explicitly added with `--ro-file` or `--rw-file`.

For example:

```sh
limen --ro ~/notes --rw ~/scratch -- codex
```

With the default hidden HOME, the agent cannot see unrelated files such as
`~/Documents` or `~/.aws` unless one is the current project or another explicit
mount. In this example, it can read `~/notes`, and it can read and modify the
real host directory `~/scratch`.

Use a dry run to see the resolved HOME mode and all mounted host paths:

```sh
limen -n -- codex
```

## Important: SSH keys

The real host `~/.ssh` directory is **not mounted by default**. Instead, Limen
mounts this separate writable host directory as `~/.ssh` inside the sandbox:

```text
Host:    ~/.local/share/limen/ssh
Sandbox: ~/.ssh
```

Therefore, every file placed in `~/.local/share/limen/ssh` is visible to the
sandbox. Limen creates `known_hosts` and, when missing, a default `config` that
contains:

```text
Host *
  IdentityFile ~/.ssh/agent_ed25519
  IdentityFile ~/.ssh/pi_agent_ed25519
  IdentitiesOnly yes
  UserKnownHostsFile ~/.ssh/known_hosts
  StrictHostKeyChecking yes
```

With that default config, SSH automatically offers only
`agent_ed25519` and `pi_agent_ed25519`. Other private-key files in the selected
directory are visible, but must be selected by changing the SSH config or by
using an option such as `ssh -i ~/.ssh/another_key`.

Limen puts per-agent wrappers for `ssh`, `scp`, and `sftp` on `PATH`. These
wrappers explicitly use `~/.ssh/config`. Git is also given an SSH command that
uses this config.

Select a different dedicated SSH directory with:

```sh
limen --ssh-dir ~/.local/share/limen/ssh/work -- codex
```

For project-local keys, run:

```sh
limen init --ssh
```

This creates `.limen/ssh` and adds `ssh-dir .limen/ssh` to the project config.
A `.limen/ssh` directory by itself does not activate project-local SSH.

Expose the user's real SSH directory only when deliberate:

```sh
limen --real-ssh -- codex
```

This mounts the real host `~/.ssh` read-only. The agent can read private keys
from it and use them for authentication, but cannot modify the directory.

### SSH agent sockets

Limen does not clear the inherited `SSH_AUTH_SOCK` environment variable. With
the default read-only host-root mount, a host SSH-agent socket may therefore be
reachable if its socket path is visible and its permissions allow access. In
that case, identities loaded into the host SSH agent may be usable even though
the real `~/.ssh` directory is hidden.

To avoid exposing a reachable host agent socket, unset it when launching Limen:

```sh
env -u SSH_AUTH_SOCK limen -- codex
```

Using `--host-root none` also prevents ambient access to host paths that are not
mounted explicitly. `--no-net` prevents outbound network use regardless of
which key material is visible.

## Common commands

Run Codex in the current project:

```sh
limen -- codex
```

Start Bash in the sandbox:

```sh
limen
```

Print the sandbox plan without starting a command:

```sh
limen --dry-run -- codex
```

The short form is `limen -n -- codex`. A dry run is the easiest way to check
which host paths will be readable or writable.

Make the project read-only:

```sh
limen --cwd read -- codex
```

Disable network access:

```sh
limen --no-net -- codex
```

Use the locked profile, which hides HOME and makes the project read-only:

```sh
limen --profile locked -- codex
```

Use a different project directory:

```sh
limen --project /path/to/project -- codex
```

The `--` delimiter ends Limen's options. Everything after it is the command
that runs inside the sandbox.

## Adding read-only and writable folders or files

Limen calls additional directory mounts “binds.” A bound directory appears
inside the sandbox at the same absolute path it has on the host.

Give the sandbox read-only access to a host directory:

```sh
limen --ro ~/notes -- codex
```

The agent can inspect `~/notes`, but cannot modify it through that mount.

Give the sandbox read-write access to a host directory:

```sh
limen --rw ~/scratch -- codex
```

Changes made in `~/scratch` are real host changes and remain after Limen exits.

Several directories can follow one option:

```sh
limen --ro ~/notes ~/reference --rw ~/scratch ~/generated -- codex
```

The options can also be repeated:

```sh
limen --ro ~/notes --ro ~/reference --rw ~/scratch -- codex
```

Short aliases are available:

```sh
limen -r ~/notes -b ~/scratch -- codex
```

- `-r` and `--ro-bind` are aliases for `--ro`.
- `-b` and `--bind` are aliases for `--rw`.

Bind source directories must already exist. Limen will reject a missing path.
Shell expansion happens before Limen starts, so forms such as this work in
shells that support brace expansion:

```sh
limen --rw ~/{scratch,generated} -- codex
```

The current project is already writable under the default profile, so it does
not need an additional `--rw` bind. A useful restricted pattern is to make the
project read-only and then allow writes only to one existing subdirectory:

```sh
mkdir -p ./generated
limen --cwd read --rw ./generated -- codex
```

Use `--ro`, not `--rw`, for source material that an agent only needs to read.
Before granting write access, remember that sandbox writes to an `rw` directory
directly modify the host directory.

### Individual files

Expose a single existing regular file read-only without exposing its entire
directory:

```sh
limen --ro-file ~/notes/context.md -- codex
```

Expose a single file read-write:

```sh
limen --rw-file ~/results/output.json -- codex
```

The file appears at the same absolute path inside the sandbox. Several files
can follow one option, and the options can be repeated:

```sh
limen \
  --ro-file ~/notes/context.md ~/notes/rules.md \
  --rw-file ~/results/output.json \
  -- codex
```

File sources must already exist, must be regular files, and cannot be symlinks.
`ro-file` prevents writes through the sandbox mount. Direct writes through an
`rw-file` mount update the real host file.

File binds are applied after directory binds. This allows a read-only file
inside a writable directory, or a writable file inside a read-only directory:

```sh
limen --rw ~/config --ro-file ~/config/credentials.json -- codex
limen --ro ~/results --rw-file ~/results/output.json -- codex
```

If the same file is supplied to both `--rw-file` and `--ro-file`, the read-only
mount wins.

#### Writable-file limitation

An `rw-file` bind supports programs that open and overwrite the existing file.
It does not support replacing that file with another file. Programs using an
atomic-save sequence like this will fail at the final rename:

```text
write output.json.tmp
rename output.json.tmp over output.json
```

This affects tools such as `sed -i` and editors or formatters that use atomic
saves. For those programs, place the file in a dedicated directory and expose
that directory with `--rw`:

```sh
limen --rw ~/results -- codex
```

## Configuration files

Frequently used options can be stored as directives in configuration files.
Limen reads configuration in this order:

1. `~/.config/limen/config` — personal configuration for every project;
2. `.limen` or `.limen/config` — configuration belonging to the project;
3. the selected preset; and
4. command-line options.

Later scalar settings override earlier ones. Directory binds, file binds, and
`persist` entries are additive.

Configuration uses directive syntax, not command-line option syntax:

```text
profile external
cwd write
home hidden
host-root read
net on
agent-tools read

ro ~/notes
ro ~/reference
rw ./generated
rw ~/scratch
ro-file ~/notes/context.md
rw-file ./generated/result.json
persist .codex
```

Do not put leading dashes in a config or preset:

```text
# Correct
rw ./generated

# Incorrect
--rw ./generated
```

Blank lines, lines beginning with `#`, and inline comments are allowed:

```text
ro ~/notes          # readable reference material
rw ./generated      # writable build output
```

Paths beginning with `~/` are resolved against the real host HOME. Relative
paths are resolved from the project directory. Consequently, this project
config:

```text
ro ~/notes
rw ./generated
```

exposes the host user's `~/notes` read-only and the project's `generated`
directory read-write.

Config and preset files must be regular files, cannot be symlinks, and cannot
be group- or world-writable. Directories used by `ro` and `rw` must exist before
Limen starts. Sources used by `ro-file` and `rw-file` must be existing regular
files and cannot be symlinks.

### Project configuration

Create the expanded project layout:

```sh
limen init
```

This creates:

```text
.limen/
  config
  presets/
```

A project may instead use a single `.limen` file. Running `limen init` migrates
that file to `.limen/config`.

Project-local `ro`, `rw`, `ro-file`, `rw-file`, and `ssh-dir` entries are shown
for confirmation before they are applied. Non-dangerous paths can be accepted
non-interactively with:

```sh
limen --yes-project-config -- codex
```

Sensitive paths require explicit dangerous-config approval:

```sh
limen --allow-dangerous-project-config -- codex
```

Only use that flag after checking the project configuration, preferably with a
dry run. Ignore all project-local configuration with:

```sh
limen --no-project-config -- codex
```

## Presets

A preset is a named collection of Limen directives with an optional default
command. Personal presets live at:

```text
~/.config/limen/presets/NAME
```

Project presets live at:

```text
.limen/presets/NAME
```

When both exist with the same name, the project preset wins.

Example preset named `review`:

```text
profile locked
ro ~/notes
rw ./review-output
net off
---
codex
```

Everything above `---` is Limen configuration. Everything below it is the
default command, with one argument on each line.

Run the preset:

```sh
limen --preset review
```

Add more Limen options for one run:

```sh
limen --preset review --ro ~/extra-reference
```

Replace the preset's default command:

```sh
limen --preset review -- bash
```

Project-preset directory binds, file binds, and `ssh-dir` entries receive the
same confirmation and dangerous-path checks as project configuration.

## Persistent agent state

Agent caches and configuration are kept separately under:

```text
~/.local/state/limen/<agent>/
```

Some programs write directly into HOME rather than using XDG state paths. Use
`--persist` to preserve only the required home-relative directory:

```sh
limen --persist .codex -- codex
```

The equivalent config directive is:

```text
persist .codex
```

This maps sandbox `~/.codex` to the selected agent's persistent state without
exposing the rest of the real HOME directory.

## Useful safety pattern

For reviewing a project while allowing output in only one directory:

```sh
mkdir -p ./review-output
limen \
  --profile locked \
  --rw ./review-output \
  --no-net \
  --dry-run \
  -- codex
```

Remove `--dry-run` after checking the printed access plan.

For the complete command-line reference:

```sh
limen --help
```
