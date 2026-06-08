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

The example project layout lives in:

```text
examples/project/.limen/
```

Copy `.limen/` into a project when you want project-local config, presets, and
an optional project-local SSH directory:

```text
PROJECT/.limen/
  config
  presets/
  ssh/
```

Limen uses `PROJECT/.limen/ssh` automatically when that directory exists and no
`ssh-dir` directive or `--ssh-dir` CLI option is set.

## Comments

Config and preset files support comments. Blank lines and lines starting with
`#` are ignored. Inline comments are also ignored:

```text
rw ./generated  # writable build output
```
