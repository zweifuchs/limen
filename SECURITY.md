# Security Policy

## Supported Versions

Security fixes are provided for the latest released minor version.

| Version | Supported |
| ------- | --------- |
| 0.1.x   | Yes       |
| Older   | No        |

## Reporting a Vulnerability

Please do not open a public issue for a suspected vulnerability. Use the
repository's GitHub **Security** tab and select **Report a vulnerability** to
send a private report.

Include the affected Limen version, operating system, Bubblewrap version,
configuration or command used, observed impact, and reproduction steps when
possible. You should receive an acknowledgement within seven days. Details
will remain private until a fix and coordinated disclosure are ready.

## Security Scope

Limen restricts filesystem access by constructing a Bubblewrap mount
namespace. It is designed to reduce accidental or overly broad host access; it
is not a virtual machine or a complete security boundary.

In particular:

- sandboxed processes share the host kernel;
- Limen does not install a seccomp policy;
- the host root is readable by default, except for paths hidden or replaced by
  more specific mounts;
- network access is enabled unless `--no-net` is used; and
- the caller's environment is inherited, so credentials stored in environment
  variables remain visible unless they are removed before starting Limen; and
- explicitly writable binds, agent state, shared tools, and selected SSH
  directories remain writable by the sandboxed process.

Reports about escapes from the intended resolved mount policy, unsafe path
handling, unintended exposure of the real home or SSH material, or bypasses of
project-config validation are in scope. Kernel and Bubblewrap vulnerabilities
should also be reported to their respective upstream projects.
