# Workspace and proposals

Folio Grove lets a person choose a folder, inspect proposed filenames and collections, and identify entries needing review.

## Sub-features

- `workspace.choose-folder`: choose a folder in the macOS app.
- `workspace.sample`: load the app’s disposable sample files.
- `workspace.scan`: produce a non-mutating review plan from the CLI.
- `workspace.review-needed`: expose unknown files as needing review rather than filing them automatically.

## How to get to it (user POV)

- Launch Folio Grove and choose **Choose folder…** on the welcome screen, or from the sidebar once a folder is open.
- Launch Folio Grove and choose **Try sample files**.
- In a terminal, run the scan command against a disposable folder.

For native AX verification, identify the welcome-screen **Try sample files** button by name, then confirm the sample Inbox contains the editable **Proposed filename** controls, **Collection** pickers, a disabled **Select** control for the review-needed item, and the visible reason text. The generated fixture is the only folder this recipe may mutate.

Use the **Workspace** menu to find the page and filing shortcuts. Enter a filter with zero matches and verify the empty state. Clear the filter to restore the original rows. Selection, collection and source-action accessibility labels identify the original filename.

## Driving it with control-grove

Preconditions: `scripts/control-grove doctor` reports the CLI binary and OS.

- Scan a disposable folder: `scripts/control-grove scan /tmp/grove-verify --dry-run`; expect proposal JSON and no moves.
- Inspect a review-needed item: add a disposable unknown-extension file, scan again, and expect a proposal with `shelf` set to `review`.
- UI sample: open the app, choose **Try sample files**, and capture the visible proposal list and an item’s reason.

## Gotchas

- `scan` does not create a file plan; redirect stdout to a JSON file when preparing a reviewed apply.
- iCloud files not downloaded locally are skipped.
- The app uses the selected folder’s contents, so do not point it at a shared or personal directory.
