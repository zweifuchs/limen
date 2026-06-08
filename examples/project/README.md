# Example Project

This is a minimal example of the expanded project-local limen layout.

Copy the `.limen/` directory into a real project when that project needs local
sandbox policy, project presets, or a project-local SSH directory.

```text
.limen/
  config
  presets/
    codex
    local-agent
  ssh/
    README.md
```

The `ssh/` directory is intentionally empty except for documentation. Put agent
SSH keys there only when you want this project to use project-local SSH
material. Avoid committing private keys.
