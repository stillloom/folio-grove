# Workspace and proposals

Folio Grove lets a person choose a folder, inspect proposed filenames and collections, and identify entries needing review.

## Sub-features

- `workspace.choose-folder`: choose a folder in the macOS app.
- `workspace.sample`: load the app’s disposable sample files.
- `workspace.scan`: produce a non-mutating review plan from the CLI.
- `workspace.review-needed`: expose unknown files as needing review rather than filing them automatically.
- `workspace.finder-service`: send selected local files from one Finder folder to the packaged app for review.

## How to get to it (user POV)

- Launch Folio Grove and choose **Choose folder…** on the welcome screen, or from the sidebar once a folder is open. A newly opened folder starts on **Overview**; choose a collection card to drill into its exact destination in **Inbox**.
- Launch Folio Grove and choose **Try sample files**. It opens six fictional, disposable documents in a newly created temporary folder; choosing it again creates a different folder.
- In a terminal, run the scan command against a disposable folder.
- In Finder, select one or more regular files in the same disposable folder and choose **Services → Review Selected Files in Folio Grove**.

For native AX verification, identify the welcome-screen **Try sample files** button by name, then confirm **Overview** shows collection cards. In the sample Inbox, confirm the review table has **Original**, **Proposed filename**, and **Destination** columns, editable **Proposed filename** controls, **Collection** pickers, a disabled **Select** control for the review-needed item, and the visible reason text. The generated fixture is the only folder this recipe may mutate.

Use the **Workspace** menu to find the page and filing shortcuts. Enter a filter with zero matches and verify the empty state. Search a scanned document with a natural-language phrase such as **flight to Tokyo**; its row must remain visible because of its already extracted local text, without re-reading the folder or contacting a service. Clear the filter to restore the original rows. Selection, collection and source-action accessibility labels identify the original filename.

## Driving it with control-grove

Preconditions: `scripts/control-grove doctor` reports the CLI binary and OS.

- Scan a disposable folder: `scripts/control-grove scan /tmp/grove-verify --dry-run`; expect proposal JSON and no moves.
- Inspect a review-needed item: add a disposable unknown-extension file, scan again, and expect a proposal with `shelf` set to `review`.
- Image suggestion: add a text-free photograph, scan it, and inspect any proposed scene filename before filing. A scene label is optional; low-confidence or competing labels retain the original filename, and every image remains review-only.
- UI sample: open the app, choose **Try sample files**, and capture the visible proposal list and an item’s reason.
- Finder Service: package and launch the app, select two fixture files in Finder, invoke **Review Selected Files in Folio Grove**, and capture the Inbox showing exactly those two original filenames. Confirm that the files still exist at the folder root before choosing a move. Select files from two folders separately and expect the service to reject the mixed-folder request.

## Gotchas

- `scan` does not create a file plan; redirect stdout to a JSON file when preparing a reviewed apply.
- iCloud files not downloaded locally are skipped.
- The app uses the selected folder’s contents, so do not point it at a shared or personal directory.
- Finder Service accepts only local regular files from one non-project folder; it rejects a mixed-folder selection or any selection containing a hidden file, unfinished download, or unavailable placeholder.

## Duplicate inspection and Quick Look

In a disposable folder, create two differently named text files with the same bytes and a third of the same size with different contents. On Overview choose **Find duplicates…**. Only the identical pair should appear. Close the sheet, open a collection, and choose **Quick Look** from a row’s source menu. Confirm the preview shows the original file. Compare the folder contents and hashes before and after both actions.

On the packaged welcome screen, check that the sidebar and welcome mark show the same three parallel stripes as the Finder icon in both appearance modes.

Open a folder, start a move confirmation, then invoke the Finder service on a smaller selection from that same folder. Verify the old confirmation closes and only the new selection can be filed. If the new scan fails, the previous rows must be cleared.
