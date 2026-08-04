# Contributing

Contributions to Limen are welcome. For substantial changes, open an issue
first so the behavior and security implications can be discussed.

## Development Setup

Limen is a dependency-light Bash script for Linux. Development requires Bash
4.3 or newer, Bubblewrap, GNU coreutils, and ShellCheck.

Clone the repository, make a focused change, and run:

```sh
tests/run-tests.sh
```

The suite checks Bash syntax, runs ShellCheck when it is installed, and tests
the main configuration and dry-run behaviors.

## Project Guidelines

- Keep `limen` as a dependency-light Bash script unless a change clearly needs
  a larger rewrite.
- Add or update tests for behavior changes.
- Keep configuration and preset examples in directive syntax.
- Keep project-local SSH selection explicit with `ssh-dir`; the presence of a
  `.limen/ssh` directory alone must not enable it.
- Update `README.md`, examples, and `CHANGELOG.md` when user-visible behavior
  changes.
- Preserve compatibility where practical and explain intentional breaking
  changes in the pull request.

## Pull Requests

Keep commits and pull requests narrowly scoped. Describe what changed, why it
changed, any security implications, and how it was tested. Ensure the full test
suite passes before requesting review.

For security vulnerabilities, follow [SECURITY.md](SECURITY.md) instead of
opening a public issue or pull request.
