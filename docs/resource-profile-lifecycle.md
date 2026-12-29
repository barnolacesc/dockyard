# Terminal lifecycle measurements

This companion to the [#334](https://github.com/barnolacesc/dockyard/issues/334) CLI fixture measures how the Dockyard process grows as it keeps more occluded terminal surfaces alive. Run it separately from the query and watcher batches, on a Mac with an active display.

## Repeat the measurement

Use the same checkout, Ghostty revision, build configuration, display scale and memory pressure for comparison runs. From the repository root, build the shared profiling app and the small standalone host. Omit the first step if the profiling app has already been built from this checkout.

```sh
scripts/resource-profile/build.sh app
scripts/resource-profile/build.sh lifecycle
python3 -B scripts/resource-profile/matrix.py lifecycle
```

The matrix runs three fresh hosts at each of 0, 1, 3, 10 and 20 surfaces. Each count uses one worker and gets a separate turn through `~/.local/bin/mac-torn` where installed. The short batches through 10 surfaces use `--small`. The 20-surface batch uses `--estimate-mib 960` to leave room for the children and render resources. These are scheduling estimates. The matrix writes one aggregate JSON file per count to `build/resource-profile/results/views-*.json`, with build, hardware and process priority (`nice`) metadata. To keep repeats separate, pass a fresh directory with `--output`.

Every host runs in a private temporary directory with an empty home, a minimal environment, Ghostty's built-in defaults and a silent, time-limited child per surface. Each child leaves a local readiness marker and replaces itself with `/bin/sleep` for up to 90 seconds. Teardown destroys the cached surfaces and exits the host. The runner checks that the marked processes disappeared and the temporary directory was removed. Treat any errors or unverified cleanup as a failed batch.

## Read the results

- **Control and workload.** The zero-surface host initializes AppKit, libghostty, the cache and a blank panel. One surface gives the warmed terminal reference. At higher counts each synthetic workstream gets one cached terminal. The probe mounts each once through `TerminalSurfaceHost`, sets visibility with `TerminalSurfaceCache.updateOcclusion` and verifies that all children survive with only one view mounted. The panel stays off screen throughout.
- **Timing.** Launch covers process spawn through all initial mounts and child ready markers. Switches cover 20 round-robin changes per run from selection through attachment, sizing and first-responder acquisition. Quit covers cache teardown through process exit and collection of the small result. These are terminal host timings. They exclude full Dockyard startup, Git refresh, rendering a visible frame, tmux reconnect and agent execution.
- **Steady state.** After a 500 ms settling period, the probe measures process CPU over one idle second (100% equals one core). Mach `phys_footprint` and resident size are sampled at the end, in MiB. Child memory is excluded. Pressure labels show start/end pairs. Distributions report sample count, minimum, median, nearest-rank p95 and maximum. At low counts the p95 equals the maximum.

For this pilot, flag a memory signal for review only if the median footprint at 20 surfaces exceeds the one-surface median by at least 64 MiB **and** at least three times the larger within-count range. Compare matched pressure and display scale, using three or more fresh hosts per count. Check that the intermediate counts support the direction of change. Repeat mixed or unstable batches before drawing a conclusion. This threshold is a local screening heuristic for [#351](https://github.com/barnolacesc/dockyard/issues/351).

## Pilot observations

The pilot used an Apple M4 with 16 GiB on macOS 26.7, Xcode 26.2, Debug `a95c802` and Ghostty `332b2ae`. Each host used an 800 × 600 point panel at 1×, priority `nice 0` and recorded warning pressure at both endpoints. Counts ran in ascending order with normal system caches left in place. All 15 hosts passed. The runner verified all 102 child exits and all 15 temporary directory removals. Development smoke tests were separate from this matrix.

Values are medians over three hosts per count. The switch column pools 60 changes at each applicable count.

| Surfaces | Hidden | Footprint MiB | RSS MiB | Idle CPU % | Launch ms | Quit ms | Switch ms median / p95 |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 0 | 0 | 10.860 | 49.281 | 0.015 | 94.208 | 7.823 | — |
| 1 | 0 | 79.673 | 65.391 | 1.063 | 135.383 | 30.753 | — |
| 3 | 2 | 120.813 | 89.969 | 1.200 | 192.774 | 53.839 | 2.573 / 4.765 |
| 10 | 9 | 242.642 | 151.984 | 1.597 | 189.749 | 153.584 | 3.271 / 8.402 |
| 20 | 19 | 366.236 | 217.484 | 2.845 | 290.770 | 293.179 | 4.823 / 8.659 |

With one mounted terminal throughout the idle sample, **19 additional hidden terminals added 286.563 MiB** to the median host footprint. The one-surface range was 0.109 MiB and the 20-surface range was 13.515 MiB. The increase clears both the 64 MiB floor and the 40.545 MiB variability threshold. Intermediate counts support that result.

This warrants reviewing the isolated #351 experiment after #334. The increase includes the terminal engine, views and rendering resources. This pilot leaves them intact and cannot establish how much memory detaching a view would recover, or whether a tmux pane would return safely.
