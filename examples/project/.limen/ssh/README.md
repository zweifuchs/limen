# Project SSH Directory

Limen uses this directory as the sandbox `~/.ssh` directory when project config
or a project preset contains:

```text
ssh-dir .limen/ssh
```

Limen creates `known_hosts` and a default `config` here when needed.

Do not commit private keys. In a real project, add ignore rules such as:

```gitignore
.limen/ssh/*
!.limen/ssh/README.md
```
