# Profiling resource queries on macOS

Use this [#334](https://github.com/barnolacesc/dockyard/issues/334) fixture to separate the cost of a new `dy resources` client from work done by the control server. It builds a temporary copy of the production Swift sources with timing probes. It leaves the installed app, preferences, agent sessions and polling policy alone.

## Reproduce

Use the [source build prerequisites](install-from-source.md), Python 3, tmux, a logged-in Mac with a display and a built, pinned Ghostty submodule. Start in the repository root with committed product sources. A linked checkout can point `DY_PROFILE_GHOSTTY` at another checkout of the pinned submodule with its XCFramework already built.

```sh
scripts/resource-profile/build.sh
python3 -B scripts/resource-profile/matrix.py all
python3 -B scripts/resource-profile/report.py --require-complete > build/resource-profile/report.json
```

The build and matrix runners take a separate foreground turn with `~/.local/bin/mac-torn` when available. They invoke commands directly on Macs without the queue. No Xcode project or probe is installed. The build uses XcodeGen, Debug, testability and the debug dylib on the host architecture. Run phases `app`, `server` or `lifecycle` separately to retry a build. After a product change rebuild all three.

One worker issues foreground reads sequentially. The workload retains Dockyard's internal concurrency. Each measurement gets a turn of its own. Short control runs use the queue's small or estimated-memory classes. A three-watcher test takes an unrestricted-size exclusive turn. On a shared Mac the matrix can spend much longer waiting for an eligible turn than actually sampling.

To repeat a case without pooling it with earlier observations, choose a fresh output directory. The small control below runs twice, then the primary case takes four turns of five reads. Each turn starts a new server and fixture.

```sh
python3 -B scripts/resource-profile/matrix.py 3-4-0 --repeat 2 --output build/control
python3 -B scripts/resource-profile/matrix.py 3-70-0 --output build/reference
python3 -B scripts/resource-profile/report.py build/reference
```

Run `python3 -B -m unittest discover -s scripts/resource-profile` for the fast analysis tests. On shared Macs, prefix this short single-worker test with `~/.local/bin/mac-torn --small --`.

## Cases

- A case name is **visible workstreams – registered trees – simultaneous watch clients**. Registered trees include the main checkout. The controls have only the main checkout and one linked tree per visible workstream. Large repositories have 70 trees, including unused linked trees. Each repository has a single tracked file, a local main branch, clean branches at the same commit, and no upstream. The `upstream` case adds local tracking refs without fetching.
- Each visible workstream has a private tmux pane and a known PID. A single test process listens on a kernel-assigned loopback port. Other panes sleep. Every successful read must map each PID and port to its exact workstream. A process, port or owner mismatch fails the batch.
- The matrix crosses 3, 10 and 20 visible workstreams with both repository sizes and 0, 1 or 3 actual `dy watch` clients. It records 20 timed reads for 3-70-0, three for every other cell and three for each sensitivity check. All timed foreground reads request 100 ms. Each fixture gets one excluded warm-up read. Filesystem caches stay enabled. There is no artificial cache flush.
- `queue` separately invokes the optional local `mac-torn status` against the temporary home. Inspect `queueResult` for timeouts or unavailability. This checks status-query latency, independent of any real queued work. The core cases disable the optional status lookup.
- `lifecycle` measures launch, switching, idle load, retained memory and quit in [isolated terminal hosts](resource-profile-lifecycle.md). Keep this distinct from control-server startup and shutdown. Timing either host excludes launch of the full Dockyard UI.

## Interpretation

Use `cases` in the JSON report. Each timing distribution shows the sample count, minimum, median, nearest-rank p95 and maximum. At three observations the p95 equals the maximum. Treat these small control samples as diagnostics. Compare like builds, pressure, hardware and case definitions. Check `batchNice` alongside memory pressure, since the local queue may lower scheduling priority under pressure. The report rejects mixed resource builds, failed reads, bad counts, incomplete watcher coverage, incomplete Git inspection and unverified cleanup. With `--require-complete` it also checks the primary sample size, the rest of the matrix, the upstream control and five lifecycle counts. Retain failed batches for review. A failed or short batch cannot certify the baseline.

| Field | Boundary |
| --- | --- |
| `roundTripMs` | Spawn a fresh client through reading its output and waiting for process exit. |
| `clientMs` | Time outside the RPC, including process startup, decoding, formatting and exit. |
| `ipcMs` | RPC duration less measured server handling. This residual includes socket I/O, request encoding and decoding, peer checks and scheduling. |
| `serverMs` | Controller handling through response encoding. Watch timings cover building the snapshot through the response marker, excluding event diffing and transmission. |
| `phaseMs` | Consecutive elapsed intervals inside one request. Concurrent work is measured at the enclosing barrier. `processes` includes the requested sampling delay. `ports` covers the subsequent port scan. |
| `inventory`, `perWorkstream`, `orphanDetails` | Path lookup and filtering, Git status for visible workstreams and checks on otherwise unused linked trees. Only the owner of a shared task records the latter two phases. |
| `gitWait`, `joinedGitReads` | Time waiting for the Git task after the preceding phase and count of requests that joined an existing inspection. The owner records any final wait after its inspections. |
| `launches` | Successful Git, tmux and optional queue subprocess starts in the server. Missing tools count as zero. Client creation, fixture setup and test instrumentation are excluded. |
| `gitOutcomes` | Abnormal outcomes across warm-up, foreground reads, initial snapshots and whole idle polls. `unavailable` counts visible workstreams without Git status. `emptyHead` and `headExitError` identify empty or failed revision checks. `outputOrExitDeadline` identifies an incomplete pipe read or process wait. |
| `idle`, `foreground`, `watchIdle` | Host CPU, reaped child CPU and host RSS during a quiet second, foreground reads and the watcher-only interval. 100% CPU equals one core. The watch interval can include work that straddles a boundary. |

## Expected work after #335

This fixture has no orphan sessions. A resource read launches `2 + visible` tmux processes and zero Git processes. An actual orphan session requires registered paths for all candidate projects to determine ownership, including ambiguous matches. This lookup runs once per repository and omits branch and remote status. The resource projection preserves the UI title, process attribution order and partial estimates. Queue status has a 200 ms deadline on this path. Helpers taking longer report `timeout` with no queue details. Doctor and full snapshots retain the one-second deadline.

Initial watch snapshots need one Git process per reader for the path inventory. The inspection owner also runs `12 × visible + 3 × inactive` Git commands. Inactive trees exclude the main checkout, registered workstreams and orphan session directories. A poll only runs the `12 × visible` commands needed to evaluate changes. With tracking refs those multipliers are 7 and 2. A poll produces no queue or orphan worktree fields on the wire, so those checks are omitted. Each reported watch group must contain a real inspection. Failed HEAD reads, skipped commands and missing sharing markers are evidence gaps.

A matching reader can join a Git inspection started less than 250 ms ago on the same controller. The key includes the project filter, authorized IDs, sample interval, Git executable, workstream IDs, directories and selected inactive trees. Results leave the table before the task completes. Every caller samples its own tmux roots and processes, claims descendants and resolves policy independently. Control actions perform their own live checks.

Each watcher requests a 100 ms initial snapshot. Subsequent polls use the controller's existing zero-delay sample after the one-second polling sleep. The driver requires at least two complete idle polls per client. Window counts omit partial boundary polls. For steady rates, `watchCycles` uses each client's full intervals between consecutive poll starts, then sums rates across clients. This includes the natural one-second sleep. A separate 940 ms wait positions foreground reads near the next poll and is outside the idle interval. `overlappingWatchers` counts distinct poll streams that actually intersect each foreground server interval, including polls that finish during shutdown. Watcher startup and shutdown are separate from steady-state rates. Never infer overlap from the requested client count.

## Initial baseline

The [pilot evidence](https://github.com/barnolacesc/dockyard/pull/355) uses product revision `a95c802`, Debug on an Apple M4 with 16 GiB, macOS 26.7, Xcode 26.2, Git 2.49.0 and tmux 3.6a. Use the harness at `251a195` to reproduce the original case. The baseline expected `2 × (5 + 5 × linked trees) + 12 × visible` Git processes per snapshot without upstreams and `2 × (2 + 4 × linked trees) + 7 × visible` with tracking refs.

With three visible workstreams and 70 registered trees, the first 20 reads had a median of 842.922 ms and nearest-rank p95 of 912.144 ms. Fifteen ran under normal memory pressure and five under warning pressure. Git launched 736 processes per read. Two detailed passes over the worktree inventory consumed 76.1% of the total elapsed time. The 100 ms sample, client startup and IPC together accounted for much less. This motivated path-only discovery and a separate resource projection.

In the separate queue control, all three timed reads returned resource data with `macTorn.summary` set to `timeout`. The installed status command waits one second to sample system load before printing. That already consumes the server's one-second timeout. Keep that cost visible when comparing the core matrix with a real installation.

An incomplete Git inspection can drop 11 subsequent launches in a clean workstream without upstream tracking, even when resource ownership is correct. The driver rechecks every visible HEAD against the fixture commit after timing. It stores only the Boolean `headsVerified`. If a batch fails the count or Git outcome checks, report the observed timing, mismatches and affected snapshots separately. Keep the failed results when rerunning the scenario.

## Isolation and cleanup

The driver uses a new private directory under the system temporary directory, an empty home, a restricted environment, a fresh read-only control socket and a random, separately rooted tmux socket. It starts no Coding Agent. On completion or interruption it stops its own clients, drains the server, stops only its temporary tmux server and verifies child exit and directory removal. A second run creates all new identities. Check `cleanup` on each batch, `cleanupVerified` on each lifecycle group and an empty `gaps` array before accepting results.

The persistent artifacts live under `build/resource-profile/` unless you choose another output directory. Keep only the aggregate report for comparison. Discard the generated build directory after review. The harness writes no real repository data, terminal text, environment dump, process ID, socket path or port number to the results. It emits no telemetry.
