# Example Project

This is a minimal example of the expanded project-local limen layout.

Copy the `.limen/` directory into a real project when that project needs local
sandbox policy, project presets, or explicit project-local SSH.

```text
.limen/
  config
  presets/
    codex        # isolated agent state via persist
    local-agent  # local-model agent (profile local)
    local-dev    # local agent with HOME and skills access
    tool-mix     # ro tools + rw agent state
  ssh/
    .gitignore
    README.md
```

The `ssh/` directory is selected only when project config or a project preset
contains `ssh-dir .limen/ssh`. Put agent SSH keys there only when you want this
project to use project-local SSH material. Avoid committing private keys.
