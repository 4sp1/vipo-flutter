# 01 — Spec vendor & regeneration

> **For agentic workers:** REQUIRED SUB-SKILL: Use supervised-plan-execution to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace `tooling/openapi.json` with the 2.0.0 snapshot of 4sp1/vipo-go's spec and regenerate the dart-dio client so `TimerApi`/`TimerState` exist.

**Architecture:** The vendored spec is the single source of truth (per #53/​#52): no hand-merges, the file is replaced wholesale from the pinned upstream commit, then the existing `tooling/generate_api.sh` pipeline does the rest untouched.

**Tech Stack:** OpenAPI generator (dart-dio, needs JDK), Flutter SDK, jj.

---

### Task 1: Vendor the upstream spec

**Files:**
- Modify: `tooling/openapi.json` (replaced wholesale)

- [ ] **Step 1: Download the pinned snapshot, replacing the current file**

```bash
download-url="https://raw.githubusercontent.com/4sp1/vipo-go/019d4321a57e7047c23b301f49744d5663854aae/openapi.json"
```

Fetch that URL with the `download` tool directly to `/Users/malikbenkirane/swarm/vipo-flutter/dev/tooling/openapi.json` (overwrite without warning is intended). If the raw fetch fails, fall back to the local jj workspace: `git -C /Users/malikbenkirane/swarm/vipo-go/dev show 019d4321a57e7047c23b301f49744d5663854aae:openapi.json > tooling/openapi.json` — a `git show` read-only command, acceptable as data extraction, not VCS state change.

- [ ] **Step 2: Verify the vendored file is the right one**

```bash
grep -o '"version": *"[^"]*"' tooling/openapi.json
grep -c '"TimerState"' tooling/openapi.json
```

Expected: `2.0.0` and a nonzero count (`TimerState` schema present). If version is still `1.0.0`, STOP and report — a write-back or wrong-commit fetch occurred.

- [ ] **Step 3: Commit with caveman-commit (core-commands sequence)**

Message:

```
feat(tooling): vendor openapi 2.0.0 snapshot

Upstream 4sp1/vipo-go @ 019d4321; wholesale replace, v1 spec gone.
```

1. `mktemp`
2. Read the temp file (required even though empty)
3. Write the message above to it
4. `jj describe --stdin < "/tmp/tmp.XXXXXX" && rm "/tmp/tmp.XXXXXX" && jj new`

### Task 2: Regenerate and verify

**Files:**
- Regenerated: `lib/data/api/**` (never hand-edited)

- [ ] **Step 1: Run the generator**

```bash
./tooling/generate_api.sh
```

Expected: no errors (script does pub get + build_runner internally). If `openapi-generator` is missing: `brew install openapi-generator` (needs a JDK), then rerun.

- [ ] **Step 2: Verify generated surface**

```bash
ls lib/data/api/src/api/
grep -n "getTimerState\|startTimer\|pauseTimer\|resumeTimer\|stopTimer\|cancelTimer" lib/data/api/src/api/timer_api.dart | head -6
grep -n "class TimerState\|class TimerStatus\|class TimerPauseInterval\|class TimerStartRequest" lib/data/api/src/model/*.dart
```

Expected: `timer_api.dart` listed; all six operationsIds found; the four generated classes exist (`timer_state.dart`, `timer_status.dart`, `timer_pause_interval.dart`, `timer_start_request.dart`). Note the casing dart-dio emits for the `overtime_paused` enum variant — record it, it feeds sub-plan 02.

- [ ] **Step 3: Analyzer + tests stay green**

```bash
flutter analyze
flutter test
```

Expected: `No issues found!` (generated files carry `// ignore_for_file: type=lint`); pre-existing tests pass — the v2 additions don't touch existing behavior.

- [ ] **Step 4: Smoke-test the new client getter**

```bash
grep -n "timerApi" lib/data/api/vipo_api.dart
```

Expected: a `timerApi` getter/factory member on the `VipoApi` barrel (dart-dio emits one per generated Api class); if absent, STOP and report — the generator templating changed.

- [ ] **Step 5: Commit with caveman-commit**

Message:

```
feat(api): regenerate client from openapi 2.0.0

Adds TimerApi + TimerState family generated from the vendored
snapshot; no hand edits under lib/data/api/.
```

1. `mktemp`
2. Read the temp file
3. Write the message
4. `jj describe --stdin < "/tmp/tmp.XXXXXX" && rm "/tmp/tmp.XXXXXX" && jj new`

Run: `flutter test` once more before finishing the sub-plan. All green → tick the two `01-spec-vendor` boxes in `00-index.md` in a **separate commit**: message `docs(plans): mark 01-spec-vendor done in v2-fact-tuple`.
