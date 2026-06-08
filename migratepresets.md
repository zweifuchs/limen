# Migrating Presets

Limen presets no longer use argv-style files. They now use the same directive
syntax as project config.

Old presets used one command-line argument per line:

```text
--persist
.codex
--ro
~/wiki
--host-root
none
---
codex
--model
gpt-5
```

New presets use one limen directive per line:

```text
persist .codex
ro ~/wiki
host-root none
---
codex
--model
gpt-5
```

The command section after `---` is unchanged: it is still one command argument
per line. Only the limen wrapper options before `---` changed.

## Common Mappings

```text
--profile MODE            -> profile MODE
--agent NAME              -> agent NAME
--cwd MODE                -> cwd MODE
--home MODE               -> home MODE
--host-root MODE          -> host-root MODE
--no-host-root            -> no-host-root
--agent-tools MODE        -> agent-tools MODE
--agent-tools-dir DIR     -> agent-tools-dir DIR
--ssh-dir DIR             -> ssh-dir DIR
--workspace               -> workspace
--cwd-alias PATH          -> cwd-alias PATH
--real-ssh                -> real-ssh
--persist PATH            -> persist PATH
--ro DIR / -r DIR         -> ro DIR
--rw DIR / -b DIR         -> rw DIR
--net                     -> net on
--no-net                  -> net off
```

Invocation controls do not belong in preset files:

```text
--preset / -p
--dry-run / -n
--help / -h
--no-project-config
--yes-project-config
--allow-dangerous-project-config
```

Pass those on the command line instead.

## Lookup Order

Presets are loaded from:

```text
PROJECT/.limen/presets/NAME
~/.config/limen/presets/NAME
```

Project presets take precedence over global presets with the same name.

Global config, project config, presets, and CLI options are applied in this
order:

```text
~/.config/limen/config
project config
selected preset
CLI options
```

Later scalar settings override earlier scalar settings. Binds and persisted
paths are additive.
