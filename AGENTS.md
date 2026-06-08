# AGENTS.md

Guidance for agents working on this repository.

- Keep `limen` as a dependency-light Bash script unless a requested change
  clearly needs a larger rewrite.
- Run `tests/run-tests.sh` after behavior changes. The test suite includes
  `bash -n` and ShellCheck when available.
- Config and preset files use directive syntax. Do not reintroduce argv-style
  preset examples.
- Project-local SSH is explicit. A `.limen/ssh` directory alone does not select
  SSH; use `ssh-dir .limen/ssh` in project config or a preset.
- The repo `.gitignore` ignores `.limen`, so example files under
  `examples/project/.limen/` must be force-added intentionally.
