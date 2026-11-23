---
name: limen-project-setup
description: Analyze a project and create, audit, or update its project-local Limen setup. Use when asked to design, generate, revise, or validate .limen, .limen/config, .limen/presets, project-local presets with default commands, or a complete .limen/ directory, including deciding ro/rw/path/env/unset-env/hide/ro-file/rw-file/persist/profile/net/workspace/agent-tools directives, desktop/notify/audio/runtime-socket session services, and whether project-local SSH should be configured with ssh-dir .limen/ssh.
---

# Limen Project Setup

## Goal

Create the smallest useful project-local Limen configuration for the current
project. Prefer a flat `.limen` file for one simple project config. Use the
expanded `.limen/` layout when project presets or project-local SSH files are
needed.

## Workflow

1. Inspect the project before proposing config:
   - Read existing `.limen`, `.limen/config`, `.limen/presets/*`, README files,
     AGENTS.md, package/build files, test config, Docker/Compose files, Makefiles,
     scripts, and obvious generated-output directories.
   - Use `rg --files` or equivalent fast listing first. Avoid reading large
     generated directories, dependency directories, caches, build artifacts, and
     secrets.
   - Check whether Limen is available as `limen`, a repo-local `./limen`, or
     `lm`. Prefer `limen` or `./limen` for scripted setup and validation. Treat
     `lm` as a convenience alias/wrapper that may only exist in the user's
     interactive shell; use it only when the current shell resolves it. If
     behavior or syntax is unclear, run the resolved command with `--help` or
     read the README in the local Limen runtime/repository before deciding.

2. Build an agent visibility map:
   - Start from the agent's default view: the current project directory and its
     normal subdirectories are visible, but sibling directories, parent
     directories, home directories, and external symlink targets are not
     available unless Limen exposes them.
   - Find nested symlinks with a non-destructive command such as
     `find . -type l -print`. Resolve each target with `readlink` or
     `realpath` where possible.
   - Group symlinks as internal targets, external existing targets, missing
     targets, and sensitive/dangerous targets. Internal targets usually need no
     directive. External targets are candidate `ro` or `rw` binds and must be
     shown to the user before writing.
   - Find nested `.limen` files, `.limen/config` files, and `.limen/presets/*`
     under the project. Read directive lines and extract referenced `ro`, `rw`,
     `path`, `hide`, `ro-file`, `rw-file`, `ssh-dir`, and `agent-tools-dir`
     paths.
   - Group nested Limen references as internal, external, missing, and
     sensitive/dangerous. Surface them even when they are already visible inside
     the project, because their referenced paths may not be visible to the
     agent.
   - Inventory SSH availability without reading secret material: identify
     whether the shared Limen SSH directory, real `~/.ssh`, project `.limen/ssh`,
     or explicit `ssh-dir` candidates exist. List public keys, `config`, and
     `known_hosts` filenames when helpful. Never print, copy, inspect, or infer
     private key contents.
   - Inventory session services without reading their data: list entry names
     in `$XDG_RUNTIME_DIR` (normally `/run/user/UID`) and note `WAYLAND_DISPLAY`.
     Limen hides this directory by default; see step 5.
   - Present the grouped visibility map before proposing final directives. The
     user has the last say on whether each candidate becomes `ro`, `rw`, `hide`,
     an SSH choice, or ignored.

3. Infer access needs conservatively:
   - Project source itself normally does not need an explicit `rw` directive;
     Limen makes the project writable by default unless the user selects a
     locked/read-only profile.
   - Add `rw DIR` only for host directories outside the project, or for explicit
     project paths that must remain writable under a locked/read-only project
     profile.
   - Add `ro DIR` for external reference material the agent should inspect but
     not modify, such as docs, notes, model files, or shared local resources.
   - Add `path DIR` to prepend an executable lookup directory without changing
     filesystem access. Pair it with `ro DIR` or `rw DIR` when an external
     directory also needs to be exposed. Project-local PATH additions always
     require dangerous approval because they can shadow commands.
   - Add `env NAME=VALUE` for literal sandbox environment settings and
     `unset-env NAME` to remove inherited variables. Do not use them for
     Limen-managed variables such as `HOME`, `PATH`, or the XDG state paths;
     use the `path` directive above to extend executable lookup. Project-local
     environment changes always require dangerous approval.
   - Add `hide DIR` to mask an existing sensitive subdirectory of an otherwise
     exposed directory, such as `ro ~/wiki` plus `hide ~/wiki/private`. The
     hidden directory appears empty and read-only. Hidden directories are
     applied after directory binds, and file binds after hidden directories, so
     a later `ro-file` or `rw-file` can expose selected files inside it.
     Hiding is path-based: if the same host directory is reachable through
     another path or an additional bind, hide that path separately.
   - Add `ro-file FILE` when only one existing regular file is needed and its
     containing directory should remain hidden.
   - Add `rw-file FILE` only for direct in-place updates to one existing regular
     file. Atomic-save programs that rename a temporary file over the target
     need a focused `rw DIR` bind instead.
   - Add `persist PATH` for home-relative agent state that should survive while
     keeping the rest of HOME hidden, such as `.codex` or a tool-specific config
     directory.
   - Use `profile local` only when the tool clearly needs broad read access to
     the user's real HOME, such as a local-model assistant. Otherwise prefer the
     default external profile.
   - Use `net off` only when the project task should normally run offline.
   - Use `cwd read` when the project should be read-only by default; add focused
     `rw` exceptions for writable outputs.
   - Use `workspace` or `cwd-alias PATH` only when the tool benefits from a
     stable sandbox path such as `/workspace` or `/src`.
   - Use `agent-tools write` only when the sandbox should install or update
     shared Limen agent tools. Use `agent-tools none` when shared tools should
     not be exposed.
   - For external symlink targets, recommend `ro` when they look like source,
     docs, references, model files, or inputs. Recommend `rw` only when they
     look like generated output, caches, build artifacts, or deliberately
     writable work areas.
   - For unknown external symlink targets or nested Limen references, ask the
     user to choose `ro`, `rw`, `hide`, `ro-file`, `rw-file`, or ignore as
     applicable.

4. Evaluate SSH explicitly:
   - Do not assume `.limen/ssh` should be used just because the directory exists.
   - Ask whether the project needs SSH at all, what SSH keys or public
     identities may be available, and whether it should use shared agent SSH,
     real host SSH, a separate explicit SSH directory, or project-local SSH.
   - Configure project-local SSH only with `ssh-dir .limen/ssh`.
   - If project-local SSH is chosen, prefer `limen init --ssh` when available.
     Otherwise create `.limen/ssh/README.md` and `.limen/ssh/.gitignore` when
     they do not already exist. Do not create, copy, print, or inspect private
     keys.
   - Treat `--real-ssh` and `real-ssh` as high-sensitivity choices that require
     explicit user approval.

5. Evaluate session services:
   - Limen replaces the runtime directory with an empty private tmpfs, removes
     `DBUS_SESSION_BUS_ADDRESS`, and masks `/run/docker.sock`. Commands that need
     a desktop or container service fail inside the sandbox until it is granted.
   - Grant only what the project demonstrably uses. Detect needs from files, not
     guesses:

     | Evidence in the project | Suggestion | Consequence to state |
     | --- | --- | --- |
     | Headed Playwright/Puppeteer/Cypress/Selenium, Electron, Tauri, GTK/Qt apps, dev servers that open a browser | `desktop` (or only `runtime-socket <WAYLAND_DISPLAY>`) | Can open windows; `desktop` also includes notifications and audio with microphone. Headless tests need nothing. |
     | Audio libraries or tools (PortAudio, `sounddevice`, `pyaudio`, PipeWire/Pulse/ALSA clients, speech or voice features) | `audio` | Playback and microphone recording. |
     | Scripts or agents that send `notify-send` or desktop notifications | `notify` | Notifications only, through a filtered D-Bus proxy. |
     | `compose.yaml`, `docker-compose.yml`, Testcontainers, Makefile/scripts calling `podman` | Prefer running container steps outside Limen; otherwise `runtime-socket podman/podman.sock` for rootless Podman | Containers can mount HOME; this bypasses the sandbox. |
     | Scripts calling rootful `docker` | Prefer running them outside Limen; only `runtime-dir host` works | Docker group access is root-equivalent; legacy mode also exposes systemd, compositor, and terminal IPC. |
     | Keyring use (`keyring`, libsecret, Git or `gh` credential helpers) | A token in a dedicated env file or tool config instead | Keyring sockets expose every stored secret. |

   - Prefer `desktop` in the user's global config (`~/.config/limen/config`)
     when the user wants it everywhere; put it in project config only for a
     project-specific need.
   - Never suggest `runtime-socket` for the session bus (`bus`), systemd,
     compositor IPC (niri, sway, Hyprland), terminal IPC (Alacritty, kitty),
     `at-spi`, kwallet/keyring, `gnupg`, or the document portal (`doc`). These
     can start host processes, inject input, or expose secrets. Suggest
     `runtime-dir host` (legacy behavior) only when the user explicitly accepts
     losing this protection.
   - For every proposed session-service directive, write its consequence in one
     sentence in the "Why" list so the user can approve it knowingly.

6. Decide whether to write directly:
   - If the user asks to set up or create Limen config, write the minimal
     unambiguous `.limen` files directly.
   - Use `limen init` when the expanded layout is wanted and the command is
     available; it creates `.limen/config` and `.limen/presets`, and migrates an
     existing flat `.limen` file to `.limen/config`.
   - Ask before writing only when a choice is ambiguous, risky, likely to expose
     sensitive material, or requires creating/deleting/moving non-Limen project
     files.
   - For ambiguous items, present a short proposed config and explain each
     `ro`, `rw`, `path`, `env`, `unset-env`, `hide`,
     `ro-file`, `rw-file`, `persist`, `profile`, `cwd`, `home`, `net`,
     `workspace`, `agent-tools`, `ssh-dir`, `desktop`, `notify`, `audio`,
     `runtime-socket`, and `runtime-dir` directive.
   - Do not write ambiguous external symlink targets, nested Limen references,
     or SSH choices until the user has selected `ro`, `rw`, `hide`, SSH mode, or
     ignore.
   - Mark uncertain items as questions instead of guessing.

7. Write using Limen directive syntax:
   - Keep comments short and useful.
   - Do not use removed argv-style preset syntax.
   - Missing `ro` and `rw` source directories no longer hard-fail: Limen warns
     and offers to create it (the default), ignore the bind, or stop. Without a
     terminal, Limen takes the create default automatically. Still prefer
     existing directories, or state explicitly that a missing directory will be
     created when the config is used.
   - Ensure every `hide` target is an existing directory; Limen rejects missing
     hidden paths.
   - Ensure every `ro-file` and `rw-file` source is an existing regular file and
     not a symlink. Do not create a missing file without explicit user approval.
   - Prefer relative paths for project-local directories, such as
     `rw ./generated`.
   - Prefer `~/...` for intentional home-relative paths.
   - For project presets, write Limen directives first. Add a line containing
     only `---` only when the preset should define a default command, then write
     one command argument per line after the separator.
   - Remember that project presets in `.limen/presets/NAME` take precedence over
     global presets with the same name.
   - Modify only Limen setup files unless the user explicitly asks for broader
     changes: `.limen`, `.limen/config`, `.limen/presets/*`,
     `.limen/ssh/README.md`, and `.limen/ssh/.gitignore`.
   - Do not delete, move, or rewrite unrelated project files. Preserve existing
     `.limen` comments and directives unless changing them is necessary for the
     requested setup.

8. Validate:
   - Run `limen --yes-project-config --dry-run -- true` or the repo-local
     equivalent from the project when available. For preset work, include
     `-p NAME`; if the preset has a default command, `limen -p NAME --dry-run`
     is also useful.
   - Use `lm --yes-project-config --dry-run -- true` only when the current shell
     resolves `lm`.
   - Check the dry-run output for the `Hidden host paths:` section when `hide`
     directives are configured.
   - Note that a non-interactive dry run creates missing `ro`/`rw` bind
     directories automatically; mention that side effect when it occurs.
   - If dangerous project binds are intentionally configured, explain why and use
     `limen --allow-dangerous-project-config --dry-run` only after the user has
     agreed. Check the `Runtime directory` section for session-service grants.
   - Tell the user that the next interactive start shows each access-expanding
     setting with a one-line explanation and asks for confirmation. Limen
     remembers approval for the selected preset, agent and sandbox permissions.
     A different agent, edited file or changed grant requires fresh approval. Never approve on the
     user's behalf, and never delete or write `LIMEN_STATE_HOME/.approvals`.
   - If `limen` is unavailable, validate with shell checks where possible and
     clearly state that the dry run was not performed.

## Output Shape

When presenting visibility before final config, use this compact structure:

```text
Agent visibility map:

External symlink targets:
- path -> target: suggested ro|rw|hide|ro-file|rw-file|ignore, reason

Nested Limen references:
- file:line directive target: suggested ro|rw|hide|ro-file|rw-file|ignore, reason

Session services:
- detected need: evidence file -> suggested desktop|notify|audio|runtime-socket NAME|none

SSH availability:
- shared agent SSH: present|missing, visible identities/files
- project SSH: present|missing, selected only with ssh-dir .limen/ssh
- real host SSH: present|missing, use only with explicit approval

Questions:
- Choose ro, rw, hide, ro-file, rw-file, or ignore for ...
```

When proposing before writing, use this compact structure:

```text
Proposed .limen/config:
...

Why:
- directive: reason

Questions:
- ...
```

When finished, summarize what was written, why each directive exists, and the
validation command/result. Ask follow-up questions only for unresolved access or
SSH decisions.

## Directive Reference

Use only current directive syntax in config and preset files:

```text
profile external|local|locked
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
runtime-dir private|host
desktop
notify
audio

ro DIR
rw DIR
path DIR
env NAME=VALUE
unset-env NAME
hide DIR
ro-file FILE
rw-file FILE
persist HOME_RELATIVE_PATH
ssh-dir DIR
runtime-socket NAME
```

## Safety Rules

- Never add broad writable access to HOME, `/`, system directories, SSH keys,
  cloud credentials, kube config, password stores, Limen config/state/data
  directories, or shared agent tools unless the user explicitly requests it and
  accepts the risk.
- Never treat project-local SSH as implicit.
- Never write private key material or secret values into `.limen` files,
  examples, logs, or responses.
- Preserve existing user config and comments when updating an existing file.
- Be careful: do not modify or delete files outside the Limen setup unless the
  user explicitly asks for that broader change.
