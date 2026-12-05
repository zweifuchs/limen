# Adding files and directories to running Limen sessions

Status: proposed, not implemented. Feasibility checked on 2026-10-30 against
Limen commit `2795b99`.

The main use case is discovering that a running agent needs one more host
directory or individual file. The user should be able to grant that access
without restarting the agent or losing its session. Adding access is the
priority; removing access is an optional later extension and must not delay
the first version.

The core operation worked in an isolated local experiment without host root
privileges. A focused implementation looks feasible with moderate effort:
roughly several engineering days for integration, path handling, and tests.
That estimate covers the bounded scope below, not arbitrary changes to every
mount or support for every Linux configuration.

## Initial scope and proposed interface

Support adding existing regular files and directories, with explicit read-only
or read-write access, from a second terminal on the host. Keep grants local to
the selected running session. Configuration and presets continue to describe
access for future launches; live grants do not automatically edit those files.

Illustrative CLI only; these commands do not exist yet:

```sh
limen sessions
limen attach SESSION --ro ~/reference
limen attach SESSION --rw ~/exports
limen attach SESSION --ro-file ~/documents/specification.pdf
limen attach SESSION --rw-file ~/config/example.conf
limen mounts SESSION
```

Reuse the existing distinction between directory and file grants. Start with
the same absolute source and destination paths, as the current bind options
do. Display the resolved source, sandbox destination, and access mode. Support
a preview that validates the request without changing the filesystem.

The initial version can require sessions started with the new Limen version.
Attaching to arbitrary processes or discovering older sessions is unnecessary.
Adding devices, changing networking, changing process environment variables,
and automatically reloading edited presets are outside this first version.
Mounting a directory does not change the running agent's `PATH`.

## Current implementation

The `limen` Bash script constructs `BWRAP_CMD` once and finishes with
`exec "${BWRAP_CMD[@]}"`. It has no session registry or runtime mount interface.
Relevant code locations are `add_directory_bind`, `add_file_bind`,
`add_hidden_dir`, `collect_plan_mounts`, and the final `BWRAP_CMD` construction.

Preserve the dependency-light Bash launcher. Add a small helper for the Linux
namespace and mount operations; a large rewrite or a privileged system daemon
is not required by the demonstrated approach. The experiment used Python with
`ctypes`; a small compiled C helper is another implementation option. Choose
the language and packaging before implementation. Do not copy architecture-
specific syscall numbers from a throwaway experiment into portable code.

## Feasibility experiment

Test environment: Linux `7.2.11-200.fc44.x86_64`, Bubblewrap `0.12.0`, and
util-linux `2.41.5`, running as the ordinary host user.

The isolated Bubblewrap sandbox used a read-only host root, a private `/tmp`,
isolated `/dev`, `/proc`, and IPC and UTS namespaces. Source files lived in a
temporary host directory hidden by the sandbox's private `/tmp`. Destination
placeholders were created inside that private `/tmp`. A Python process remained
running inside the sandbox throughout the checks and performed the reads and
writes itself.

| Added source | Mode | Result in the already running process |
| --- | --- | --- |
| Regular file | Read-only | Read succeeded; write failed with `EROFS` |
| Directory containing a file | Read-only | Read succeeded; write failed with `EROFS` |
| Regular file | Read-write | Write succeeded and changed the host file |
| Directory containing a file | Read-write | Write succeeded and changed the host file |

All four added mounts could also be unmounted while unused. Subsequent lookups
reached the original sandbox placeholders underneath. Those placeholders could
contain sandbox-local data; unmounting does not inherently make a path absent.
Temporary test resources were removed; no existing user session was modified.

A plain `mount --bind /proc/self/fd/SOURCE_FD DEST` after entering the target
namespaces failed in the experiment. Passing an open source descriptor alone
was insufficient. Creating a detached mount in a temporary staging namespace
and transferring it to the sandbox worked.

This proves the basic mount transfer and access modes on this machine. Missing
destination parents, concurrent path changes, nested mounts, session lifecycle,
and compatibility with other hosts still need implementation tests.

## How the mount transfer works

The key Linux interfaces are `setns`, `unshare`, `open_tree`, `mount_setattr`,
and `move_mount`. A detached mount is a bind mount held by a file descriptor
before it is attached to a destination path.

1. From the host, identify and validate the target session. Open its mount
   namespace at `/proc/PID/ns/mnt`, and retain descriptors needed to resolve its
   filesystem root. Protect against process exit and PID reuse.
2. Obtain the user namespace that **owns the mount namespace** using
   `ioctl(mount_namespace_fd, NS_GET_USERNS)`. Do not assume that
   `/proc/PID/ns/user` is that namespace. They were different in the experiment;
   Bubblewrap can create a nested user namespace for the sandboxed program.
3. In a separate helper process, enter that owning user namespace. This grants
   namespace-local capabilities to the host caller where permitted; it does
   not grant root privileges on the host.
4. Create a temporary mount namespace with `unshare(CLONE_NEWNS)`, retaining
   the host filesystem view. Make its mounts recursively private so staging
   operations cannot propagate outside it.
5. Clone the explicitly selected host source with
   `open_tree(..., OPEN_TREE_CLONE | O_CLOEXEC)`. The resulting detached mount
   can be transferred between mount namespaces.
6. Set the mount attributes **before** attachment using `mount_setattr`.
   The probe set `MOUNT_ATTR_NOSUID | MOUNT_ATTR_NODEV`, plus
   `MOUNT_ATTR_RDONLY` for a read-only grant. Preserve applicable existing
   restrictions and define recursive behavior for directory submounts.
7. Enter the target mount namespace. Resolve and prepare the destination
   securely within the target filesystem. This must not accidentally create
   directories or files in the host filesystem underneath.
8. Attach the detached mount with
   `move_mount(tree_fd, "", destination_fd, "", ...)`, using the appropriate
   empty-path flags. Descriptor-relative destination handling is the intended
   implementation; the probe used simple precreated paths.
9. Verify the resulting mount and record the grant. Close all descriptors and
   exit the helper. The existing agent process sees the new mount without an
   agent restart; an application may still need to refresh its own file list.

Conceptual sequence, not executable implementation:

```text
host: validate session; open target namespace and root descriptors
helper:
    setns(owner_of_target_mount_namespace, USER)
    unshare(MOUNT)
    make_staging_mounts_recursively_private()
    tree = open_tree(validated_host_source, CLONE)
    mount_setattr(tree, requested_access_and_restrictions)
    setns(target_mount_namespace, MOUNT)
    destination = prepare_and_open_validated_target()
    move_mount(tree, destination)
host: verify and record the successful grant
```

No host filesystem descriptor or namespace capability should be passed to the
agent. The helper performs a specific host-authorized operation and exits.

## Integration and path rules

Session discovery needs a stable identifier and the actual sandbox process,
not merely a command name or the Bubblewrap launcher PID. Investigate
Bubblewrap's `--info-fd` or `--json-status-fd` for startup registration. Store
session identity, process start information, namespace identity, and live
grants in host-controlled runtime storage, outside the writable project and
agent state. Validate identity on each operation and prune stale entries.
Use held descriptors or pidfds where appropriate to handle exit races; a
recorded numeric PID alone is insufficient.

Control originates from the host terminal. Do not expose a mount-control
socket to the sandbox. Mode `0700` alone does not separate processes running
as the same host user; placement and sandbox mount visibility matter too.

For a bounded first version:

- Accept existing regular files and directories. Validate actual source and
  destination objects, not just strings. Reject ambiguous symlink paths until
  their semantics are explicitly supported; path checks followed by unchecked
  path-based operations are vulnerable to concurrent replacement.
- Create missing destination parents only where the sandbox has suitable
  private writable storage. A missing target under a read-only parent may
  require a clear error. Never expose the whole host parent just to make one
  file mountable, or silently make an unrelated parent writable.
- Detect overlapping mounts. Reject additions that would cover an existing
  project, state, hide, or other child mount until preservation rules exist.
  Report existing grants and reject conflicting duplicates.
- Decide whether directory grants include nested source mounts. If included,
  apply restrictions recursively and verify them. The probe used a simple
  directory without submounts.
- Serialize modifications to one session. Record grants only after successful
  attachment, and handle the case where attachment succeeds but recording
  fails without claiming that the mount was never added.
- Keep explicit additions session-scoped and visible in `limen mounts`.
  Unsupported kernel features or permissions must produce a clear error,
  without silently retrying with `sudo` or broadening access.

Existing file-bind limitations also apply: direct writes affect the host file,
but saving by atomically renaming a replacement over the mountpoint can fail.
A host-side replacement of the source pathname can also leave the bind mount
pointing to the older file object. Exposing the containing directory is an
alternative only when that broader access is intended.

## Implementation and verification order

1. Choose and package the small helper; reproduce the transfer with robust
   descriptor handling on the supported host environment.
2. Add session registration, listing, identity validation, and stale cleanup.
3. Add explicit file and directory attachment, preview, grant reporting, and
   the bounded destination and overlap rules above.
4. Test with a process that was already running before attachment: read-only
   denial, writes reaching the selected host source, and isolation of other
   sessions and ungranted paths. Cover hidden HOME, missing and read-only
   parents, symlinks and replacement races, nested mounts, overlap rejection,
   process exit, stale identity, and concurrent requests.
5. Run `tests/run-tests.sh`, update user documentation and the changelog, and
   verify that ordinary startup and dry-run behavior remain correct.

Do not make optional removal a dependency of these steps.

## Optional later removal

If removal is added, initially support only mounts registered as live grants.
Removing arbitrary startup mounts can reveal previously hidden host content.
Prefer an ordinary unmount with an understandable busy error. A lazy unmount
detaches the path but does not revoke existing file descriptors or other open
references, so it cannot promise immediate withdrawal of access. Data already
read by the agent cannot be revoked either.

## References

- [Linux open_tree](https://man7.org/linux/man-pages/man2/open_tree.2.html)
- [Linux move_mount](https://man7.org/linux/man-pages/man2/move_mount.2.html)
- [Linux setns](https://man7.org/linux/man-pages/man2/setns.2.html)
- [Linux mount namespaces](https://man7.org/linux/man-pages/man7/mount_namespaces.7.html)
- [Linux umount](https://man7.org/linux/man-pages/man2/umount.2.html)
- [Bubblewrap namespace setup](https://github.com/containers/bubblewrap/blob/main/bubblewrap.c)
