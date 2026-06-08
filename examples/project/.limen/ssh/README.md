# Project SSH Directory

When this directory exists, limen uses it as the sandbox `~/.ssh` directory if
no `ssh-dir` directive or `--ssh-dir` option is configured.

Limen creates `known_hosts` and a default `config` here when needed.

Do not commit private keys. In a real project, add ignore rules such as:

```gitignore
.limen/ssh/*
!.limen/ssh/README.md
```
