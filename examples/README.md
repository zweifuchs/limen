# Limen Examples

This directory contains copyable examples for global presets, project-local
configuration, and shared skills.

## Global Presets

Example global presets live in:

```text
examples/presets/
```

| Preset | Profile | Pattern | Use When |
|---|---|---|---|
| `codex` | external | `persist` | Isolated agent state |
| `claude` | external | native binary + writable config | Claude Code with shared skills |
| `local-dev` | local | multi `rw` | Local agent needs HOME access |
| `locked-review` | locked | read-only project | Code review without writes |
| `shared-skills` | local | `ro` shared dir | Multiple harnesses share skills |
| `tool-mix` | external | `ro` + `rw` mix | Agent runs tools but shouldn't modify them |

Copy one into your active limen preset directory:

```sh
mkdir -p "${LIMEN_CONFIG_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/limen}/presets"
cp examples/presets/codex "${LIMEN_CONFIG_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/limen}/presets/codex"
```

The Codex and Claude presets use `host-root system`. If your
`/etc/resolv.conf` links into `/run`, add a `ro-file` directive for its
existing target to the installed preset so DNS works inside the sandbox.
Find the target with `realpath /etc/resolv.conf`.

For Claude Code's native installation, use `examples/presets/claude` and
replace `/home/user` in its `CLAUDE_CONFIG_DIR` line with your absolute HOME.
The preset shares `~/.claude` with the host, keeps the native installation
read-only, and disables background binary updates inside Limen. Run
`claude update` outside Limen when needed. See
[the shared-skills setup](skills/#share-skills-with-claude-code) before launching
`limen -p claude`.

## Limen Project Setup Skill

The canonical skill in [`limen-project-setup/`](../limen-project-setup/) teaches
Codex how to inspect a repository and create or update an appropriate
project-local Limen configuration.

Install it globally for Codex from the repository root:

```sh
mkdir -p ~/.agents/skills
cp -R limen-project-setup ~/.agents/skills/
```

For Codex, the installed path is
`~/.agents/skills/limen-project-setup/SKILL.md`. Other agent harnesses may use
different skill directories or discovery mechanisms; consult the harness's
documentation rather than assuming the Codex path is portable.

See [`examples/skills/`](skills/) for installation and usage details.

## Expanded Project Layout

Create the standard expanded project layout with:

```sh
limen init
```

That creates `.limen/config` and `.limen/presets` without changing SSH
behavior. Use project-local SSH only when you want it:

```sh
limen init --ssh
```

The copyable example project layout lives in:

```text
examples/project/.limen/
```

Copy `.limen/` into a project when you want project-local config, presets, and
an optional project-local SSH directory:

```text
PROJECT/.limen/
  config
  presets/
    codex
    local-agent
    local-dev       # local agent with HOME access
    tool-mix        # ro/rw mix
  ssh/  # optional; created by limen init --ssh
```

Project-local SSH is selected explicitly with a config or preset directive:

```text
ssh-dir .limen/ssh
```

## Comments

Config and preset files support comments. Blank lines and lines starting with
`#` are ignored. Inline comments are also ignored:

```text
rw ./generated  # writable build output
```

Missing `ro` and `rw` source directories prompt to create (the default), ignore,
or stop. Use `ro-file` or `rw-file` for an existing regular file; file sources
cannot be symlinks. Missing directory binds from config or preset files are
reported with the source file and line number. Use `hide DIR` to replace an
existing directory with an empty read-only view; a later `ro-file` or `rw-file`
directive can expose a selected file inside it.
