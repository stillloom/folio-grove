# Reviewed filing and history

Folio Grove moves only reviewed proposals, writes a local batch history, and can restore a completed batch.

## Sub-features

- `filing.apply`: apply an edited review plan.
- `filing.exclude-review`: retain `review` proposals in place.
- `history.list`: show a completed batch.
- `history.undo`: restore a batch to its original location and name.
- `history.undo-file`: restore one file from a batch without disturbing the other recorded files.

## How to get to it (user POV)

- In the app, include proposals and choose **Move selected…**, then confirm the move.
- In the app, open **History** and choose **Undo batch**, or choose **Undo file** beside one recorded file.
- In a terminal, scan, inspect, apply, list history, and undo a disposable folder.

## Native accessibility recipe

Use **Try sample files** from the welcome screen; it creates the fixture. In **Inbox**, use an item’s **Collection** picker to resolve the disabled review item, edit its **Proposed filename**, then choose **Move selected…** and the confirmation dialog’s **Move N files** action. Open **History**, verify the batch and filenames, then choose **Undo file** beside one item. Confirm that item is back at the root while the other listed files remain filed and the batch now lists only those remaining files. Choose **Undo batch** to restore the rest. Inspect the generated sample folder afterward: each original file must be back at its root with unchanged bytes and `.foliogrove-history.json` must contain `[]`.

## Keyboard and recovery

With the app frontmost, open a disposable folder using Command-O. Command-2 opens **Needs review** and Command-1 returns to **Inbox**. Edit a proposed name, press Command-L and use the native menu to choose a collection for an ambiguous file. Press Command-Return to review the move. Escape must dismiss the confirmation with the directory intact. Repeat and confirm. Command-3 opens **History**. With history search cleared, Option-Command-Z restores the latest batch.

For a collision, pre-create one proposed destination under its collection. Verify that the alert names the conflicting path, the existing file retains its bytes, and the proposal can be renamed and retried. If the reviewed plan itself repeats a source or collection/name destination, verify the alert appears before any file moves and History stays empty. If earlier moves in that batch succeeded, verify the alert count and check History for those moves. Repeat appearance checks with app-scoped light and dark launches. Capture only the app window.

## Driving it with control-grove

Preconditions: a disposable folder has at least one recognized file and an inspected JSON plan.

- Save a reviewed plan: `scripts/control-grove scan /tmp/grove-verify --dry-run > /tmp/grove-plan.json`; inspect it before proceeding.
- Apply: `scripts/control-grove apply /tmp/grove-verify /tmp/grove-plan.json`; expect JSON history and a moved file under its collection directory.
- Prove history: `scripts/control-grove history /tmp/grove-verify`; expect the applied batch.
- Undo: `scripts/control-grove undo /tmp/grove-verify`; expect empty or reduced history and the original file restored at the folder root.

## Gotchas

- Applying a plan mutates files; never use a real folder.
- The CLI skips items with a `review` shelf; this is intentional.
- A changed, moved, or colliding file makes the batch fail safely instead of overwriting it.
- For a 5,000-file CLI regression check, run `scripts/benchmark BINARY 5000` only
  against a disposable generated folder. Its JSON must report 5,000 planned,
  applied, and undone files with zero command failures; see `docs/performance.md`
  for the reproducible baseline-build command.
- If an undo destination is occupied, its current file stays intact. Other files in the same batch still return to their original paths, and History retains the unresolved entry for retry.
