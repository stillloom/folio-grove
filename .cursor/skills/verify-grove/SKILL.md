---
name: verify-grove
description: Verify Folio Grove’s local macOS filing paths with the packaged app and reviewable Grove CLI.
disable-model-invocation: true
---

# Verify Folio Grove

Read the [feature map](references/features/README.md) before driving a flow. Do not call a path verified merely because the window appeared.

## Launch

Run `scripts/package-app`, then `open "dist/Folio Grove.app"`. For CLI-backed flows, use `scripts/control-grove <grove-command> …`; it builds the same Swift package. Work only in a disposable folder such as `/tmp/grove-verify-$RANDOM`.

## Doctor

Run `scripts/control-grove doctor` and preserve its JSON output, including binary and OS. A missing executable or a path outside the current checkout invalidates the run.

## Drive

Follow the matching feature file exactly. Prefer named controls and visible text. For a move or undo, collect the CLI output and inspect the filesystem afterward. Never apply a plan to a non-disposable folder.

## Evidence / proof bar

Capture the initiating user action and its observable result. UI paths need a screenshot with the Folio Grove window and a second read-only filesystem or History view after a move. CLI paths need command, JSON stdout, stderr, and exit status. State an unmet prerequisite as a skip, with its attempted command; do not substitute a different path.

## Cleanup

Close Folio Grove. Stop any Kev process started for this run. Keep evidence, then remove only the disposable verification folder created by this run. Do not delete unrelated folders or the app bundle.

## Helpers

- `scripts/check` runs unit tests and validates the local bundle.
- `scripts/control-grove doctor` reports the executable path and operating system.
- `scripts/control-grove sample` creates a disposable sample folder.
- `scripts/control-grove scan FOLDER --dry-run` writes reviewable proposal JSON.
- `scripts/control-grove history FOLDER` and `undo FOLDER` prove persistence and reversal.
