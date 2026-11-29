# Reviewed filing and history

Folio Grove moves only reviewed proposals, writes a local batch history, and can restore a completed batch.

## Sub-features

- `filing.apply`: apply an edited review plan.
- `filing.exclude-review`: retain `review` proposals in place.
- `history.list`: show a completed batch.
- `history.undo`: restore a batch to its original location and name.

## How to get to it (user POV)

- In the app, include proposals and choose **File selected…**, then confirm the move.
- In the app, open **History** and choose **Undo batch**.
- In a terminal, scan, inspect, apply, list history, and undo a disposable folder.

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
