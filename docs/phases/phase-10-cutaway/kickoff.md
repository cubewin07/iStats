# Running Phase 10 with an orchestrator

For the session that coordinates the build. What to build is in [`plan.md`](./plan.md) and [`tasks/`](./tasks/); status is in [`docs/progress.md`](../../progress.md).

## Start

Open a new Claude Code session in this project's folder, on branch `feature/cutaway`, **without** a worktree of its own. Paste:

```text
You are the orchestrator for Phase 10 (Cutaway) of iStats. Read docs/phases/phase-10-cutaway/kickoff.md and follow it, together with docs/agents/orchestrator.md, section "Claude desktop app sessions".

You coordinate and do not write feature code. I am asking you to start separate sessions for the tasks, each in its own worktree cut from feature/cutaway, at most two that build Swift at the same time.

When a session finishes, check its work yourself. If it is good, you may merge its branch into feature/cutaway on this Mac. Do not push, open pull requests or merge into main unless I ask.

Stop at every gate and wait for my answer. I will talk to the drawing session (10.1) directly.

First, summarise ADR 0019 in a few lines and ask me whether I accept it. Then start the first wave.
```

## Before the first session

1. `git branch --show-current` says `feature/cutaway` and the tree is clean.
2. The owner has answered on [ADR 0019](../../architecture/adr/0019-cutaway-redesign.md). If accepted, set its status there and in the ADR index, set 10.0 to done in `docs/progress.md`, and commit. If something changes, fix the tasks it affects first.
3. Offer the owner the open `powermetrics` check from [the 10.0 summary](../../handoffs/10-10.0-summary.md). It needs their password. Nothing waits for it.

## Order

| Wave | Sessions | Starts when |
|---|---|---|
| 1 | **10.1** drawings (no Swift) · **10.4** app data · **10.8** colours and type | ADR 0019 is accepted |
| 2 | **10.5** history · **10.7** new readings | 10.4 is merged (10.4 and 10.7 both edit `Models.swift`) |
| 3 | **10.6** calculations · **10.2** drawing kit | 10.5 is merged · **Gate 1** passed and 10.8 is merged |
| 4 | **10.9** panel frame · **10.3** parts, the CPU first | 10.2, 10.6 and 10.8 are merged and **Gate 2** passed |
| 5 | **10.10**, then **10.11** | 10.9 is merged |
| 6 | **10.12** CPU panel | 10.3 (CPU), 10.7 and 10.11 are merged |
| 7 | **10.13**, **10.14**, **10.15**, **10.16**, three at a time; **10.18** to **10.20** in order | **Gate 3** passed, and each panel's part from 10.3 |
| 8 | **10.17**, then **10.21** to **10.24** in order | The panels are merged; **Gate 4** before 10.23 |

A later wave may start early if everything its task depends on is merged and no running session edits the same files. When in doubt, wait.

**Changed by the owner on 2026-12-30:** pure code that needs no kit starts before Gate 2, and after Gate 2 up to **three** sessions may build Swift at the same time. The pictures of 10.3 are then split over several sessions.

While someone measures energy, the folder `/tmp/istats-measuring` exists: start no build and no Chrome until it is gone.

## Gates

| Gate | The owner looks at |
|---|---|
| 1, after 10.1 | The new boards on the canvas. The 40 existing boards are approved: do not restyle them |
| 2, after 10.2 | The CPU picture running on their Mac, and its energy numbers |
| 3, after 10.12 | The complete CPU panel in the running app |
| 4, after 10.22 | The whole app |

Say what to look at and how to open it, then wait. Work that does not depend on the gate goes on.

## Rules for every session

- **One task, one session, one branch** from the current `feature/cutaway`. It starts from the last commit, so commit handoffs and status first.
- **Own build folders.** `/tmp/istats-build` belongs to the main folder. A task uses `--scratch-path /tmp/istats-build-<task>` and `-derivedDataPath /tmp/istats-dd-<task>`. Shared folders break both builds.
- **Timing tests run alone.** `PanelControllerLifecycleTests`, `PanelRenderTests`, `PerformancePassTests` and any benchmark give wrong results while another session builds. A session runs the other tests; the orchestrator runs all of them after each merge, with nothing else building.
- **`docs/progress.md` is edited by the orchestrator only**, after a merge. This replaces the implementor's step of marking a task done.
- **Check the starting point first.** The app may cut a worktree from `main`. Before reading anything else, run `git merge --ff-only feature/cutaway` in the worktree. If that is not a fast-forward, stop and tell the orchestrator; reset nothing.
- **Left out by sessions, run by the orchestrator:** `PanelControllerLifecycleTests`, `PanelRenderTests`, `PerformancePassTests` and `testAppListsCostLittleWhileAPanelIsOpen`. Run the rest in parts, side by side.
- **While the folder `/tmp/istats-measuring` exists, someone is measuring:** do not build, test or run Chrome. Create it only for a measurement and remove it at once.
- **Pictures for comparison** go to `/tmp/istats-gallery-<task>/`: every board beside the app at the same size, light and dark. Look at them yourself. "Simpler than the drawing" is a defect.
- **Values:** colours only from `CutawayPalette`, sizes and type only from `CutawayTokens`, gradients and shadows only in `Drawing/Finish.swift`. Copy a new value from `reference/source/` and add it under a heading of your own; leave existing lines alone.
- **The owner's Mac:** never quit, replace or restart the running iStats, and do not start the app, because a new copy asks the old one to quit. Never quit another app. No screenshots of the desktop. No network names, addresses, drive names or serial numbers in files, tests or commits.
- **Merge one branch at a time.** `project.pbxproj` conflicts are normal: keep both sides, then build with `xcodebuild -scheme iStatsApp -configuration Debug build`.
- New interface code appears only with `-iStatsCutaway YES` until 10.23.
- Taste, so nobody drifts back: modern glass and light, no mechanical or photo-like parts, no flat simplification. See the rejected directions in [`design.md`](./design.md).

## Brief for a task session

```text
You are the implementor for task <id> of Phase 10 (Cutaway) in iStats.
Read docs/agents/implementor.md, docs/phases/phase-10-cutaway/plan.md (sections 5 and 8), the task file docs/phases/phase-10-cutaway/tasks/<file>, and what it links to. The task file is the accepted plan; no separate plan file is needed.
Follow "Rules for every session" in docs/phases/phase-10-cutaway/kickoff.md. Build folders: /tmp/istats-build-<id> and /tmp/istats-dd-<id>.
Change only the files the task names and the tests they need. Do not edit docs/progress.md. Do not push.
Done when: the task's "Done when" holds, its tests pass, docs/handoffs/10-<id>-summary.md is written, and everything is committed on your branch.
If the task file does not match the code, or a limit cannot be met, stop and say so.
Finish with: the branch, the test commands and their counts, and what you did not check.
```

For **10.1** add: "Work in `reference/source/`, whose README explains building, checking and updating the canvas. The owner will answer you directly. Two rounds of changes at most."

## After a session finishes

1. Read its summary and `git diff feature/cutaway...<branch>`. Compare it with "Done when", not with the session's own report.
2. For anything visible, compare it with its board at the same size. "Simpler than the drawing" is a defect: send it back to the same session.
3. Merge with a merge commit, build, and run all tests. If they fail, undo the merge only if it is the last commit and nothing was built on it; otherwise fix forward in that session.
4. Update `docs/progress.md`: the task's row, **Next task**, and **On disk** for new types. Commit.
5. Tell the owner in two or three sentences, and start what became possible.
