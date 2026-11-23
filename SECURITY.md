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
- commands use a separate PID namespace and `/proc`, isolating host process IDs
  and signals;
- Limen does not install a seccomp policy;
- the host root is readable by default, except for paths hidden or replaced by
  more specific mounts;
- network access is enabled unless `--no-net` is used;
- filesystem Unix sockets on visible mounts remain usable, including on
  read-only mounts and with `--no-net`. Their services may perform host actions
  beyond the sandbox's direct file access. The user runtime directory is
  replaced by an empty private tmpfs and `/run/docker.sock` is masked by
  default, because the D-Bus session bus can start unsandboxed processes
  through systemd and container sockets can mount HOME. `notify`, `audio`,
  `runtime-socket`, and `runtime-dir host` deliberately re-expose services.
  Other sockets under the host root, such as system services in `/run`, stay
  visible; `--host-root system` omits host `/run`; explicitly exposed
  directories can still contain sockets;
- abstract Unix sockets belong to the network namespace, so they remain
  reachable unless `--no-net` is used;
- the caller's environment is inherited, so credentials stored in environment
  variables remain visible unless they are removed before starting Limen; and
- explicitly writable binds, agent state, shared tools, and selected SSH
  directories remain writable by the sandboxed process.

Reports about escapes from the intended resolved mount policy, unsafe path
handling, unintended exposure of the real home or SSH material, or bypasses of
project-config validation are in scope. Kernel and Bubblewrap vulnerabilities
should also be reported to their respective upstream projects.

Generated SSH wrappers live in a read-only sandbox tmpfs, never in persistent
agent-writable files. Limen leaves existing SSH entries and their modes alone.
Managed state directories reject symlink components below the configured state
root; directory creation walks opened parents, and Bubblewrap receives the
validated directory descriptors for state and persistence mounts. Explicit host
binds still follow the documented path-based grant model.

## Explicit Device Access

By default, Limen replaces `/dev` with Bubblewrap's isolated device filesystem.
`--dev-bind PATH` and the `dev-bind PATH` directive explicitly expose an existing
character or block device at the same path, after that replacement. They never
expose a directory or create a missing device. Paths must be canonical absolute
paths beneath `/dev`, with no symlink components or control characters.
Validation runs during parsing, mount planning, and immediately before launch.
As with other path-based binds, this is not an atomic guarantee against a host
process concurrently replacing a source or its parents during startup.

A device bind grants device operations and read-write access subject to host
permissions. It is a dangerous expansion even for applications that only intend
to read. Project config and project presets therefore require typing `allow` or
`--allow-dangerous-project-config`; `--yes-project-config` does not approve it.
Explicit CLI options, global config, and user presets remain trusted.

For ALSA MIDI, prefer the individual `/dev/snd/seq` node; expose
`/dev/snd/timer` only when required. The sequencer can expose multiple MIDI
clients and ports, not just the intended controller. Do not grant audio-capture
nodes, USB directories, HOME, or an entire runtime directory for this use case.
An outer sandbox's missing devices cannot be restored by nested Limen runs.
