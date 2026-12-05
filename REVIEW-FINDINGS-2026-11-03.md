# Limen review findings and resolution

Recorded: 2026-11-03.

Reviewed revision: `d2f25165b49874b973588ca2f2e12dd4078c423a`.

## Resolution update — 2026-11-06

The twelve behavior defects below have been fixed. F05 and F14 describe limits
of the existing policy; their documentation and help text now state those
limits explicitly. Broad read-only host access remains the default. Neither
live mounts nor config includes were added as part of this work.

| ID | Resolution |
| --- | --- |
| F01 | Insert Bubblewrap's `--` boundary before every command. |
| F02 | Generate wrappers only inside a read-only sandbox tmpfs. SSH defaults are created exclusively; existing SSH entries and modes are untouched. |
| F03 | Reject state-path symlinks, create directories through opened parents, and mount validated descriptors with `--bind-fd`. |
| F04 | Require dangerous approval for directory grants containing sensitive locations, including canonical targets of symlinks. |
| F05 | Document that visible filesystem Unix sockets remain usable on read-only mounts and with `--no-net`; describe narrower host-root modes. |
| F06 | Use a private PID namespace and matching `/proc`. |
| F07 | Preserve all arguments after the command boundary in one CLI scan. |
| F08 | Extract the CLI command before merging configuration layers. |
| F09 | Preserve existing SSH directory and key permissions instead of applying file modes to every entry. |
| F10 | Use an empty config when real SSH's optional config is absent; do not prepare unused shared SSH state. |
| F11 | Normalize agent names idempotently; dot-only names become `default`. |
| F12 | Normalize persistence destinations lexically inside sandbox HOME. |
| F13 | Apply scratch mounts before project and explicit mounts, preserving grants under `/tmp` and `/var/tmp`. |
| F14 | Describe workspace aliases as working-path changes, without promising to hide the original path. |

Validation: `tests/run-tests.sh` passes, including Bash syntax, ShellCheck and
Bubblewrap runtime checks. `tests/review-regressions.sh` adds command injection,
argument parsing, approval, two-launch state manipulation, SSH, PID and scratch
mount regressions. One test substitutes a persistence path immediately before
Bubblewrap starts and verifies that the already-open directory remains mounted.

## Original assessment (historical)

The following records the original observations and proposed assessment work.
Its line numbers and unfixed-status language refer to the reviewed revision.

Status at review: observations from an initial code review and local experiments. These
findings need further assessment before choosing fixes or assigning final
severity. A reproduced behavior establishes what happened in that experiment;
it does not establish its impact on every supported system. No production fixes
or regression tests were added during the review.

The intended context is personal software for containing autonomous coding
agents. Proposed improvements should preserve the dependency-light Bash design
and focus on practical filesystem boundaries, predictable commands, and useful
diagnostics. A larger framework or enterprise policy system is not proposed.

The review covered the 2,912-line `limen` script, its documentation, and tests.
`tests/run-tests.sh` passed, including Bash syntax, ShellCheck, and the available
Bubblewrap runtime checks. The experiments used Bubblewrap 0.12.0 on Linux
`7.2.11-200.fc44.x86_64`. Passing the existing suite did not detect the findings
below.

Experiments used disposable project, HOME, config, data, and state directories.
Most fixtures were created under the repository rather than `/tmp`, because
Limen's scratch mounts cover projects under `/tmp` (F13). Tests supplied their
own environment, including `HOME`, `LIMEN_CONFIG_HOME`, `LIMEN_STATE_HOME`, and
`LIMEN_DATA_HOME`, without using real credentials. Signal tests targeted only a
new disposable `sleep` process. Socket tests used a disposable server, not a
desktop or system service. Temporary files and processes were cleaned up.

Line references below refer to the reviewed revision and will move as the
script changes. Function names are included where useful.

| ID | Finding | Evidence | Initial assessment priority |
| --- | --- | --- | --- |
| F01 | Preset command interpreted as Bubblewrap options | Runtime reproduction; narrow temporary mitigation checked | High |
| F02 | Wrapper generation follows agent-planted symlinks | Two consecutive runtime launches | High |
| F03 | Persistence backing paths can resolve outside agent state | Two consecutive runtime launches | High |
| F04 | Dangerous-path approval misses sensitive ancestors | Runtime and dry-run reproductions | High |
| F05 | Read-only host mounts expose usable Unix sockets | Runtime with disposable host service | Assess default policy and host-specific impact |
| F06 | Sandbox can signal host processes | Runtime; narrow temporary mitigation checked | Medium |
| F07 | Command arguments containing `-p` are removed | Dry-run reproduction | Medium |
| F08 | Config directory directive consumes a bare command | Recording Bubblewrap stub and actual directory creation | Medium |
| F09 | SSH preparation removes directory traversal permission | Runtime reproduction | Medium |
| F10 | Real SSH mode requires an optional config file | Runtime, offline SSH config evaluation | Medium |
| F11 | Dot-only agent names normalize to `.` or `..` | Dry-run reproduction; code inspection | Medium |
| F12 | Persistence destination follows a hidden host symlink | Runtime reproduction | Medium |
| F13 | Scratch mounts cover projects under `/tmp` | Runtime reproduction | Usability; partly documented |
| F14 | Workspace alias does not always hide original path | Runtime reproduction | Documentation and expectation mismatch |

1. **F01: preset commands can inject Bubblewrap options.**

   Location: final `BWRAP_CMD` construction, `limen:2893–2894`.

   Limen appends `CMD` after `--chdir` without a Bubblewrap `--` option
   terminator. The default command in a project preset can therefore begin with
   Bubblewrap options. The project-policy check examines preset directives, but
   does not treat these command arguments as mount grants.

   Reproduction: create a project preset with no directives and the following
   command section, replacing the HOME placeholder with the disposable HOME:

   ```text
   ---
   --bind
   /absolute/disposable/home
   /absolute/disposable/home
   /usr/bin/python3
   -c
   import pathlib; p=pathlib.Path.home()/"private"; print(p.read_text()); p.write_text("unapproved write\n")
   ```

   Launching that preset with `--profile locked --no-net` read and modified a
   previously hidden disposable HOME file. No `--yes-project-config` or
   dangerous-config approval was supplied. The reproduction worked both with
   an explicit agent name and without one. Without an explicit name,
   `basename` complained about `--bind`, but the launch still proceeded.

   In a temporary copy, inserting `--` immediately before `"${CMD[@]}"`
   blocked the example: Bubblewrap attempted to execute a program named
   `--bind`, failed, and left the host file unchanged. This was a narrow
   experiment, not a fully tested patch.

   Further assessment: verify every command source preserves this boundary,
   including presets and explicit CLI commands. Check option-like command
   names and `basename --` handling. Add a runtime regression that demonstrates
   a preset cannot introduce a mount through its command section. The user must
   select the project preset for this reproduction; merely discovering a
   project config did not trigger it.

2. **F02: host-side wrapper generation follows symlinks planted in writable state.**

   Location: `prepare_state`, `limen:865–928`, especially the redirections at
   lines 913, 918, and 923. Agent state is mounted writable at lines 2800–2807.

   Reproduction: during a first sandbox run, remove its writable
   `$AGENT_STATE/bin/ssh` wrapper and replace it with a symlink pointing to a
   disposable file in hidden host HOME. Start a second ordinary run using the
   same agent state. Before entering Bubblewrap, `prepare_state` follows the
   symlink when writing the wrapper.

   Observed result: the hidden host file was replaced with the SSH wrapper
   contents and its mode became `0755`. The sandbox did not need direct access
   to that host file during the first run. This experiment did not require a
   concurrent race.

   Further assessment: inspect parent-directory symlinks, the `scp` and `sftp`
   paths, and all host-side writes or permission changes to sandbox-writable
   state, including SSH preparation. Keep generated launch files outside
   sandbox-writable directories or mount them read-only. Evaluate safe file
   replacement with trusted parents; atomic replacement of the final filename
   alone does not address a substituted parent directory. Add a regression
   covering two consecutive launches.

3. **F03: persistence backing directories can expose hidden host paths.**

   Location: `add_persist_bind`, `limen:2595–2621`, especially construction of
   `src` at line 2616 and its writable bind at line 2620.

   The destination is checked against HOME, but the persistence source under
   `$AGENT_STATE/home` is not checked for symlink resolution outside agent state.

   Reproduction: from one sandbox, create
   `$AGENT_STATE/home/persisted` as a symlink to a disposable private directory
   in hidden host HOME. In a subsequent run using the same state, request
   `--persist persisted`. The private directory becomes available writable at
   sandbox `~/persisted`.

   Observed result: a fake private file was read and changed through the
   persistence mount. No explicit grant of that private host directory was
   needed on the second launch. The test used an absent persistence backing
   path; replacing an existing mounted persistence root was not tested.

   Further assessment: validate resolved backing paths and their parent
   components against the intended agent state root. Decide which internal
   symlinks, if any, should be supported. Assess concurrent sessions separately;
   the demonstrated failure needs no race, while a simple pre-launch path
   check is not an atomic guarantee against replacement. Include automatic Pi
   persistence in follow-up coverage.

4. **F04: dangerous-path approval does not detect containing directories.**

   Location: `is_dangerous_project_bind`, `limen:466–503`, and its use in
   `check_project_config_binds` around line 1405.

   Subtree checks ask whether a requested path lies inside a sensitive path,
   but do not ask whether a directory grant contains one. Exact sensitive paths
   such as HOME similarly do not cover their ancestors.

   Reproduction: a project config requesting `ro ~/.config/gh` was rejected
   under `--yes-project-config` as dangerous. Changing it to `ro ~/.config`
   passed. A separate fixture placed HOME and project beneath a shared parent;
   project config `rw ..` passed ordinary approval and exposed a hidden HOME
   file for reading and writing. The ancestor bind replaced the HOME overlay
   established earlier in the mount sequence.

   Further assessment: directory checks should account for sensitive paths
   beneath the requested directory as well as sensitive ancestors. Distinguish
   directory grants from individual file grants, and preserve the intended
   ability to grant ordinary HOME subdirectories. Test canonical and symlinked
   ancestors. This is a bypass of the stronger dangerous-config approval;
   ordinary grants still prompt unless ordinary approval is supplied.

5. **F05: read-only root mounts expose usable host Unix sockets.**

   Location: `HOST_ROOT_BIND_ARGS`, `limen:2323–2327`, and network namespace
   handling at lines 2318–2320.

   Reproduction: start a disposable host Unix-domain socket server outside the
   mounted project and fake HOME. From a `--profile locked --no-net` sandbox
   with the default host root, connect to its socket through the read-only root
   mount. The server received the request and wrote a marker into fake host
   HOME, where the sandbox had no direct file access.

   This establishes that filesystem Unix sockets remain usable under these
   settings. It does not establish that a particular real host service permits
   arbitrary execution. Desktop D-Bus, user-service, container-engine, or agent
   sockets require separate assessment based on which endpoints are present
   and their authorization rules. No real service was exercised.

   Bubblewrap's upstream [limitations documentation](https://github.com/containers/bubblewrap/blob/main/README.md#limitations)
   specifically warns that exposed D-Bus sockets can permit execution via
   systemd. Limen already documents inherited SSH-agent socket access; the
   broader service-access implications deserve assessment too.

   Further assessment: decide whether runtime sockets should be explicit
   grants. Assess the existing `host-root system` mode or masking selected
   runtime paths as possible defaults, while checking DNS, tool, and desktop
   compatibility. Changing the default is a policy decision, not a confirmed
   universal fix. `--no-net` should not be described as blocking every form of
   communication with host services.

6. **F06: sandboxed commands can signal host processes.**

   Location: namespace options in `BWRAP_CMD`, `limen:2856–2861`, and the
   `/proc` mount at line 2891. There is no `--unshare-pid`.

   Reproduction: create a disposable host `sleep` process, pass its PID into a
   `--profile locked --no-net` sandbox, and send it `SIGTERM`. The host process
   exited from that signal. This can matter during ordinary agent debugging
   when commands such as `pkill` target matching processes outside the project.

   A temporary copy with `--unshare-pid` no longer exposed that host PID in
   `/proc`, and the signal attempt returned `ProcessLookupError`. The host
   process remained running. That copy also contained the F01 separator fix;
   neither change was applied to the repository or tested as a complete patch.

   Further assessment: test PID isolation with agent subprocesses, interactive
   commands, cleanup, and exit-status propagation. A separate experiment trying
   to read or write a hidden host file through `/proc/PID/root` returned
   `PermissionError` on this machine. A `/proc` filesystem escape was therefore
   **not reproduced** and must not be reported as established by this review.

7. **F07: command arguments containing `-p` are silently removed.**

   Location: `split_user_args`, `limen:1571–1602`.

   The splitting pass treats `-p` and `--preset` as wrapper options even after
   a bare command has begun. In an isolated configuration,
   `limen --no-project-config -n git -p status` produced a plan whose command
   was only `git`. The command's `-p` and following `status` disappeared.

   Further assessment: stop wrapper interpretation at the command boundary and
   retain all following command arguments verbatim. Test command options with
   names also used by Limen and values that resemble wrapper options. An
   explicit `--` is a workaround, but the documented interface makes it
   optional.

8. **F08: a config directory directive can consume a bare command.**

   Location: argument flattening in `expand_config_inputs`,
   `limen:1669–1678`, combined with variadic directory-option parsing around
   lines 1910–1962.

   Reproduction: use a global config ending in `ro /absolute/fixture/project`,
   set the fixture project through `PROJECT`, and invoke `limen printf hello`
   without an explicit separator. The flattened directory directive consumed
   the command words as more directory arguments. In a process without a
   controlling terminal, Limen created project subdirectories named `printf`
   and `hello`.

   A recording `bwrap` stub received `bash` as the selected command. A real
   interactive Bash session was not started for this experiment; directory
   creation and the selected argv were directly observed.

   Further assessment: extract the command before combining configuration
   layers, and preserve boundaries between directive arguments and user input.
   Cover all variadic options and invocations with and without `--`, with and
   without a preset default command. Treat F07 and F08 as related parser work,
   with separate regressions.

9. **F09: SSH preparation removes traversal permission from subdirectories.**

   Location: `prepare_state`, `limen:886–898`.

   Reproduction: add a directory with mode `0700` under the selected shared SSH
   directory, then launch Limen normally. Its mode became `0600`, because the
   loop applies file permissions to every matching entry. The directory then
   lacks the owner's execute/search bit.

   Further assessment: restrict key-file permission changes to appropriate
   regular files and preserve directory traversal. Consider supported SSH
   layouts with key subdirectories or config includes. Symlink handling and
   host-side permission changes also need assessment alongside F02.

10. **F10: `--real-ssh` fails when the optional SSH config file is absent.**

    Location: generated SSH wrappers, `limen:913–925`, and forced
    `GIT_SSH_COMMAND` at line 2881.

    Reproduction: create a disposable real `~/.ssh` directory without a
    `config` file, then run `--real-ssh -- ssh -G example.invalid`. The command
    exited 255 with `Can't open user config file .../.ssh/config: No such file
    or directory`. This evaluated configuration offline; no SSH connection was
    attempted. The default shared-SSH mode, which creates its config, succeeded.

    Further assessment: tolerate absent user config in real-SSH mode, while
    retaining the intentional strict config for shared agent SSH. Check `scp`,
    `sftp`, Git's SSH command, and whether real-SSH mode should prepare or modify
    the unused shared SSH directory at all.

11. **F11: dot-only agent names can normalize to `.` or `..`.**

    Location: `sanitize_agent_name`, `limen:404–410`; its calls around lines
    1878 and 2254; `AGENT_STATE` construction at line 2274.

    Dry-run observations: `--agent ...` became `.`; `--agent ....` became `..`;
    `--agent ..` became `default`. The sanitizer removes only one initial dot
    per call, and explicit CLI names are sanitized twice. Environment-provided
    names can take a different number of passes.

    Code inspection shows `.` and `..` select the state root or its parent
    through `$LIMEN_STATE_HOME/$AGENT_NAME`. A runtime write through such a state
    selection was not tested. Project-supplied `agent` directives already
    require dangerous-config approval, so this observation alone is not a
    demonstrated bypass of that approval.

    Further assessment: reject reserved path components after normalization,
    make normalization consistent across input sources, and validate the final
    state bucket remains a child of the intended root.

12. **F12: persistence follows host destination symlinks that are hidden in the sandbox.**

    Location: `add_persist_bind`, especially `realpath_m` at `limen:2604`.

    Reproduction: create host `~/requested-state -> actual-state`, then run
    with hidden HOME and `--persist requested-state`. Inside the sandbox,
    `~/requested-state` did not exist, while `~/actual-state` did. The host's
    symlink was hidden, but its resolved target determined the mount location.

    Further assessment: decide whether HOME-relative persistence describes a
    sandbox destination independently of host HOME contents. Consider lexical
    normalization with traversal validation for destinations, separately from
    the source validation needed for F03. Check compatibility with existing
    persistence layouts and the automatic Pi path.

13. **F13: scratch mounts cover projects under `/tmp`.**

    Location: project mounts precede `--tmpfs /tmp` and `--tmpfs /var/tmp` in
    `BWRAP_CMD`, `limen:2868` and `limen:2886–2887`.

    Reproduction: select an existing disposable project under `/tmp` and run
    `/usr/bin/true`. Bubblewrap failed with `Can't chdir to /tmp/...: No such
    file or directory`, because the later scratch mount covered the project.

    The README already explains that scratch mounts cover earlier mounts, and
    dry-run overlap notices mention it. This is therefore a known mount-order
    consequence with a usability problem, not a newly demonstrated security
    escape. The equivalent `/var/tmp` project case was not separately tested.

    Further assessment: either support projects and explicit grants beneath
    scratch roots through deliberate mount ordering, or reject incompatible
    plans early with a useful error. Do not blindly reorder all mounts without
    checking their intended permissions.

14. **F14: a workspace alias does not always hide the original project path.**

    Location: the hiding claim in help at `limen:99–104`, root binding around
    line 2326, and `PROJECT_BIND_ARGS` around lines 2688–2713.

    Reproduction: put the project outside fake HOME, choose an existing allowed
    alias directory, and use the default read-only host root. From the sandbox,
    a project file remained visible at its original host path as well as at the
    alias. The read-only root mount still exposes the original directory.

    Further assessment: narrow the documentation to what aliasing guarantees,
    or explicitly decide whether hiding the original path is a supported
    requirement. Assess interactions with `--home read`, explicit parent binds,
    and host-root modes before adding another masking mount. The experiment
    confirmed visibility; it did not establish extra write access through the
    original path.

Suggested assessment order: first F01–F04, then host process/service policy and
command parsing, followed by SSH handling and the remaining path behavior.
Keep priorities provisional until the intended policy and compatibility impact
have been reviewed. Findings about policy defaults or documented limitations
may call for clearer documentation rather than a behavior change.

Useful follow-up work would be a small set of focused runtime regressions,
especially cases spanning two launches with the same state; shared command
boundary handling instead of independent parsing passes; and a small
`limen doctor` command for namespace support, covered mount destinations, and
missing runtime paths. These are suggestions for assessment, not agreed
implementation requirements. Address the existing launch boundary before
expanding the proposed live-mount feature.
