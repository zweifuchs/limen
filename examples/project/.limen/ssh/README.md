# Project SSH Directory

Limen uses this directory as the sandbox `~/.ssh` directory when project config
or a project preset contains:

```text
ssh-dir .limen/ssh
```

Limen creates `known_hosts` and a default `config` here when needed.

Do not commit private keys. This example directory includes a `.gitignore` that
keeps generated SSH files and private keys out of Git:

```gitignore
*
!.gitignore
!README.md
```
