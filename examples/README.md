# Limen Examples

This directory contains copyable examples for global presets and project-local
configuration.

## Global Presets

Example global presets live in:

```text
examples/presets/
```

Copy one into your active limen preset directory:

```sh
mkdir -p "${LIMEN_CONFIG_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/limen}/presets"
cp examples/presets/codex "${LIMEN_CONFIG_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/limen}/presets/codex"
```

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

`ro` and `rw` source directories must already exist. Use `ro-file` or `rw-file`
for an existing regular file; file sources cannot be symlinks. Missing bind
paths from config or preset files are reported with the source file and line
number.
