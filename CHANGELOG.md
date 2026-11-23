# Changelog

All notable changes to Limen are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed

- Hide the user runtime directory behind an empty private tmpfs, remove
  `DBUS_SESSION_BUS_ADDRESS`, and mask `/run/docker.sock` by default. The
  session bus allowed starting unsandboxed processes through systemd, and
  container sockets allowed mounting HOME. `runtime-dir host` restores the
  previous behavior.
- Isolate process IDs to prevent sandbox commands from signalling host processes.
- Apply scratch mounts before project and explicit mounts, supporting projects
  and selected files under `/tmp` and `/var/tmp` with their requested permissions.
- Clarify that workspace aliases do not hide the original path and that
  read-only mounts and `--no-net` do not block visible filesystem Unix sockets.
- Generate SSH wrappers inside a read-only sandbox mount instead of writing
  through agent-writable state. Leave existing SSH files and modes unchanged,
  and allow real SSH mode without an optional config file.
- Validate and pin state/persistence directories using Bubblewrap's `--bind-fd`
  support; reject symlink components and normalize persistence destinations
  independently of hidden host HOME symlinks.
- Require dangerous-project approval for directory grants containing HOME or
  sensitive credential/configuration directories, including symlink aliases.
- Separate commands from Limen and Bubblewrap options, preserving bare-command
  arguments and preventing preset commands from adding Bubblewrap mounts.
- Normalize dot-only agent names to the default state bucket consistently.
- Keep dry runs free of filesystem changes and defer missing bind-directory
  creation until policy approval and mount-plan validation finish.
- Initialize the sandbox working directory before resolving symlinked
  `~/.tools` mounts.
- Include writable HOME in dry-run writable paths.
- Require dangerous-config approval for project config and project preset
  directives that broaden HOME, SSH, network, host-root, project, shared-tool,
  or agent-state access, including when no explicit binds are present.
- Show project preset default commands and overrides of same-named user
  presets in the project approval prompt, and require approval for them even
  when the preset has no other directives.

### Added

- Project approval prompts explain each access-expanding setting in one line,
  and interactive approvals are remembered under `LIMEN_STATE_HOME/.approvals`
  for each preset, agent and effective sandbox policy. Changes to the reviewed
  file, directives, resolved paths or permissions require fresh approval.
- `desktop`, `notify`, `audio`, and `runtime-socket NAME` directives and
  options grant Wayland, filtered desktop notifications through
  `xdg-dbus-proxy`, PipeWire/PulseAudio sockets, or individual
  runtime-directory sockets. `desktop` bundles the low-risk services and skips
  missing ones, so it can live in the global config.
- A Claude Code native-install preset and shared-skills setup instructions,
  including persistent configuration and explicit symlink-target access.
- `--dev-bind PATH` and `dev-bind PATH` expose individual existing devices
  under `/dev` after its isolated mount, with strict path validation,
  dangerous project-policy approval, and dry-run access/provenance reporting.
- `-f` / `--find-config` searches parent directories for the nearest `.limen`
  setup while preserving the working directory and its access. The setup root
  is exposed read-only unless explicit binds override it, and project config
  and preset paths resolve relative to that root.
- A `path` directive and CLI option for adding executable lookup directories
  independently of `ro`/`rw` filesystem access, with deterministic precedence,
  duplicate removal, dry-run provenance, and dangerous project-policy approval.
- `env` and `unset-env` directives and CLI options for literal, per-variable
  sandbox environment changes with precedence and redacted dry-run reporting.
- Explicit directory symlinks grant the same access at the configured path
  and canonical target, with startup summaries and validation of conflicting
  directory, hide, and file permissions.
- Dry-run mount order, permission provenance, and notices explaining
  overlapping mounts and mounts covered by later parents.

## [0.1.0] - 2026-08-04

### Added

- Bubblewrap-based project sandboxing with read-only host access and an
  isolated home directory by default.
- External, local, and locked profiles.
- Read-only and writable directory and individual-file binds.
- Global and project-local configuration and presets using directive syntax.
- Persistent per-agent state, shared tools, and explicit SSH-directory
  selection.
- Project configuration initialization with optional project-local SSH.
- Network isolation, dry-run inspection, and project-config safety prompts.
- Copyable configuration and preset examples.
- A project-setup skill for generating project-local Limen policy.
