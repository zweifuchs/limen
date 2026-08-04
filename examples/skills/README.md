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

## Other Agent Harnesses

Skill locations are harness-specific. Another agent may use a different
directory, require a configuration entry, or not support the same skill format.
Consult that harness's documentation and install or expose the canonical
`limen-project-setup/` directory where that harness expects skills.

Making a directory visible through a Limen `ro` or `rw` bind does not by itself
make a harness discover skills there. Filesystem access and skill discovery are
separate concerns.
