# Limen Project Setup Skill

The repository's canonical skill is
[`limen-project-setup/`](../../limen-project-setup/). It teaches Codex how to
inspect a project, choose a minimal Limen policy, create or update project-local
configuration and presets, and validate the result when Limen is available.

There is no separate example copy under this directory. Keeping one canonical
skill prevents the example and the working implementation from drifting apart.

## Install For Codex

From the repository root, install the skill globally for the current user:

```sh
mkdir -p ~/.agents/skills
cp -R limen-project-setup ~/.agents/skills/
```

Codex discovers user-level skills at:

```text
~/.agents/skills/limen-project-setup/SKILL.md
```

Restart Codex if the newly installed skill does not appear. Invoke it
explicitly with:

```text
$limen-project-setup
```

It can also activate from a matching request, for example:

```text
Create a safe Limen setup for this project.
```

## Share Skills With Claude Code

Claude Code discovers personal skills in `~/.claude/skills/`. Keep
`~/.agents/skills/` as the shared library and link each skill into Claude's
directory, preserving any existing Claude-specific entries:

```sh
mkdir -p ~/.claude/skills
for skill in "$HOME"/.agents/skills/*; do
  [ -f "$skill/SKILL.md" ] || continue
  target="$HOME/.claude/skills/${skill##*/}"
  if [ ! -e "$target" ] && [ ! -L "$target" ]; then
    ln -s "$skill" "$target"
  fi
done
```

Run this again after adding shared skills. Existing entries are left alone;
check any same-named Claude-specific skill before replacing it. Individual
links leave room for Claude's own skills and downloads without writing them
into the shared library. Claude supports symlinked skill folders; see the
[Claude Code skills documentation](https://code.claude.com/docs/en/skills#choose-where-skills-load).

Use [`examples/presets/claude`](../presets/claude) with your absolute HOME in
the `CLAUDE_CONFIG_DIR` line. Limen `env` values do not expand `~` or `$HOME`.
The preset makes `~/.claude` writable and `~/.agents/skills` read-only. If a
shared skill is itself a symlink to a repository elsewhere under HOME, add an
explicit `ro` directive for that skill directory too, for example:

```text
ro ~/src/my-tool/skills/my-tool
```

Limen does not automatically expose targets of symlinks nested inside a bind.
Access to tools or data used by a skill still needs the appropriate project
directives.

Start with `limen -p claude`. After signing in, type `/` to check the available
skills, or invoke one as `/limen-project-setup`. The explicit config directory
keeps `.claude.json` inside `~/.claude`, where Claude can save it atomically;
the default host `~/.claude.json` remains separate, so initial preferences may
need to be set once inside Limen. The supported config override is documented
in [Claude Code's environment variables](https://code.claude.com/docs/en/env-vars).

## Other Agent Harnesses

Skill locations are harness-specific. Another agent may use a different
directory, require a configuration entry, or not support the same skill format.
Consult that harness's documentation and install or expose the canonical
`limen-project-setup/` directory where that harness expects skills.

Making a directory visible through a Limen `ro` or `rw` bind does not by itself
make a harness discover skills there. Filesystem access and skill discovery are
separate concerns.
