# Shared files

Open a project that has at least two active workstreams. Choose **Compare workstreams** in the **Shared files** row above the repository details. In Catalan the controls read **Fitxers en comú** and **Compara els fluxos de treball**.

A pair lists both tasks and their shared paths. Choose a task name to open it. Check the base branch, short commit ID and check time before acting. Two tasks can change different lines in one file and still merge cleanly.

- **Mute pair** moves the match into **Muted pairs**. Expand that group and choose **Unmute pair** to restore it. The mute lasts for this Dockyard session while the base and the complete set of shared paths stay the same. A resolved match can reappear if the tasks overlap again.
- **Maintenance only** groups pairs that share only the What’s New catalog, the changelog or the two main localization tables. Other shared paths come first.
- **Refresh** rereads the active worktrees, including local changes that have not yet produced a file event. **Hide comparison** stops watching. There is no background polling when the comparison is closed.
- An unavailable worktree or base makes the comparison incomplete. Check the worktree on disk and the repository’s default branch, then refresh. An unavailable comparison can never confirm that two tasks are independent.

## What is compared

The comparison uses the active workstreams of the selected project, including tasks in review. It excludes tasks displayed as done or merged. Worktrees must be registered to that repository and have distinct working directories. Two tasks using the same checkout cannot be attributed separately.

Dockyard reads a local Git inventory. It uses the remote default branch when available, then looks for `origin/main`, `origin/master`, `main` or `master`. Each worktree is compared from its merge base with that same revision. The check includes committed paths, staged and unstaged changes, deletions and non-ignored untracked files. Moves include both names. The comparison uses paths without reading file contents into the interface. It does not fetch, change branches, upload paths or send alerts.

The limit is 24 active workstreams and 4,096 changed paths per worktree. A Git response that reaches 512 KiB is treated as incomplete. The view initially shows five pairs per group and three shared paths per pair. Show more to see the rest of the pairs and up to 40 paths per pair. The full set determines whether a muted match is relevant again.

Only an expanded comparison subscribes to file events. A change discards the previous display immediately. After a short pause, the check reuses unchanged inputs and verifies the project base and participating heads again. A new base invalidates the comparison across all participants. A late reply cannot replace a newer check.

## Native walkthrough

These captures show the native comparison in a grouped macOS form with five synthetic tasks. The catalog match stays collapsed. The English example uses a narrower window and dark appearance.

![The two search workstreams share Sources/Cerca ràpida.swift, with one maintenance-only pair collapsed](images/shared-files-en.png)

![Fitxers en comú en català amb els dos fluxos de cerca i la ruta compartida](images/shared-files-ca.png)

Run this in Bash to prepare five linked worktrees in a fresh temporary directory. It prints the project path and does not launch Dockyard. Keep this synthetic run separate from the field pilot.

```bash
(
  set -eu
  for key in ${!GIT_@}; do unset "$key"; done
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  root=$(mktemp -d "${TMPDIR:-/tmp}/Shared files.XXXXXXXX")
  cd "$root"
  git init -q --template= -b main project
  cd project
  git config user.name "Pilot"
  git config user.email "pilot@example.invalid"
  search="Sources/Cerca ràpida.swift"
  catalog=Sources/Tour/WhatsNewCatalog.swift
  mkdir -p Sources/Tour
  printf '// first\n// middle\n// last\n' > "$search"
  echo '// catalog' > "$catalog"
  git add Sources
  git commit -qm "chore: seed pilot"
  for task in search-index onboarding export search-ranking themes; do
    git worktree add -q -b "$task" "../$task" main
  done
  printf '// index\n// middle\n// last\n' > "../search-index/$search"
  git -C ../search-index commit -qam "feat: index search"
  printf '// first\n// middle\n// ranking\n' > "../search-ranking/$search"
  echo '// onboarding' >> "../onboarding/$catalog"
  echo '// themes' >> "../themes/$catalog"
  echo '// export' > ../export/Sources/Export.swift
  pwd -P
)
```

1. Add the printed project to Dockyard and open all five linked worktrees as active workstreams. Expect the search pair (committed and unstaged), a maintenance-only catalog pair and no match for the untracked export file.
2. Open the project overview. Start timing when the tester chooses **Compare workstreams**. Stop when they name both search tasks and the shared file. Record elapsed time separately from the time to render the result. The target is under ten seconds.
3. Use keyboard navigation to reach each task. Activate the first, return to the project, repeat with the second, and check the selected task each time. With VoiceOver, confirm the header, base, check time, task names, path and mute action in both languages.
4. Mute the main pair. Check that the catalog-only pair remains under maintenance. Restore the muted pair, then change which paths overlap. A changed set should be visible again.
5. Undo the local edit, remove a participating workstream, switch projects during a check and change the default branch. The previous pair must disappear. In the disposable repository, try a missing default reference or failed Git command and check for an unavailable result.

## Local measurements

A disposable macOS host ran the production monitor against five linked worktrees on 30 December 2026. A wrapper counted Git commands by name. The host timed the first complete result and the first correct result after an atomic save reversed one edit. It sampled process and child CPU with `getrusage` as a percentage of one core. Each row is a single run.

| Checkout location | First result | Edit resolved | Idle CPU before opening | Idle CPU while open |
| --- | ---: | ---: | ---: | ---: |
| macOS temporary directory | 625 ms | 768 ms | 0.005% | 0.009% |
| Regular working directory | 438 ms | 676 ms | 0.006% | 0.010% |

The initial comparison started 22 Git commands, including five status reads. Reversing the edit took nine commands with one status read. An index-only event also refreshed one worktree. Moving the base refreshed all five. Both runs reported zero Git launches and zero child CPU during each quiet interval of at least six seconds. An edit after closing the comparison triggered no reads in the following two seconds.

The [#334 baseline](https://github.com/barnolacesc/dockyard/issues/334) recorded 0.01% median host CPU in the `3-70-0` quiet case with no CLI watchers. The comparison host used a different fixture and sampling window. The measurements show no recurring Git work in this test. They do not measure total idle cost in the full app.

The first temporary-directory run exposed a path mismatch. macOS can send file events under `/private/var` for a worktree opened under `/var`. After resolving the watch roots to their physical paths, the same test cleared the pair and restored it when the edit returned.

## Field pilot

The feature stays on demand while [#336](https://github.com/barnolacesc/dockyard/issues/336) collects ten real matches. The initial local check on 29 December 2026 compared two Dockyard workstreams. Both were readable and they had no paths in common. There were **0 of 10** matches to assess. No outcomes can yet be attributed to the hint.

For each new match, record its ordinal, whether it involved maintenance only, whether it changed review order, and whether it prevented repeated work. One unchanged pair counts once. Keep paths, titles, identities and file contents out of the tally. If none of the first ten matches helps, keep the comparison on demand. Automated fixtures and historical PR intersections do not count toward this pilot.
